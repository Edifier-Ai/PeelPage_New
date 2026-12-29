export const lifetime = "peelpage.pro.lifetime";
export const starterPack = "peelpage.pack.starter";
export const oneTimeProducts = new Set([lifetime, starterPack]);
export const proProducts = new Set([
  lifetime,
  ...["weekly", "monthly", "annual", "annual.winback", "yearly"].map(p => "peelpage.pro." + p),
]);
export const products = new Set([
  ...proProducts,
  starterPack,
]);

export type StoreResult = {
  source: "ios" | "android" | "rc";
  reference: string;
  product: string;
  active: boolean;
  expiry: string | null;
  owner?: string;
  needsAcknowledge?: boolean;
  linkedPurchaseToken?: string | null;
  autoRenewing?: boolean;
};

export type AllowedOwner = string | ReadonlySet<string> | null;

type Fields = Record<string, unknown>;
function fields(value: unknown): Fields {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Fields : {};
}

function ownerMatches(resolvedOwner: string, allowed: AllowedOwner): boolean {
  if (allowed == null) return true;
  const normalized = resolvedOwner.trim().toLowerCase();
  if (typeof allowed === "string") {
    return normalized === allowed.trim().toLowerCase();
  }
  for (const candidate of allowed) {
    if (normalized === candidate.trim().toLowerCase()) return true;
  }
  return false;
}

// Client JWS data is only a lookup hint. Entitlements come from the store response.
export function transactionInfo(jws: unknown): Fields {
  if (typeof jws !== "string" || jws.split(".").length !== 3) return {};
  try {
    const encoded = jws.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    return fields(JSON.parse(atob(encoded)));
  } catch {
    return {};
  }
}

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function appleResult(
  tx: Fields,
  owner: AllowedOwner,
  product: string | null,
  id: string,
  bundle: string,
  environment: string,
  fallbackOwner?: string | null,
): StoreResult | null {
  const resolvedProduct = product ?? (typeof tx.productId === "string" ? tx.productId : "");
  const txOwner = typeof tx.appAccountToken === "string" ? tx.appAccountToken.trim().toLowerCase() : "";
  const resolvedOwner = txOwner || (typeof fallbackOwner === "string" ? fallbackOwner.trim().toLowerCase() : "");
  if (!products.has(resolvedProduct) || tx.productId !== resolvedProduct || tx.transactionId !== id ||
      tx.bundleId !== bundle || tx.environment !== environment || !resolvedOwner) return null;
  if (owner != null) {
    if (!ownerMatches(resolvedOwner, owner)) return null;
  } else if (!UUID_PATTERN.test(resolvedOwner)) {
    return null;
  }
  const permanent = oneTimeProducts.has(resolvedProduct);
  if (permanent ? tx.type !== "Non-Consumable" : tx.type !== "Auto-Renewable Subscription") return null;
  const end = typeof tx.expiresDate === "number" ? tx.expiresDate : NaN;
  if (!permanent && !Number.isFinite(end)) return null;
  return {
    source: "ios",
    reference: id,
    product: resolvedProduct,
    active: tx.revocationDate == null && tx.isUpgraded !== true && (permanent || end > Date.now()),
    expiry: permanent ? null : new Date(end).toISOString(),
    owner: resolvedOwner,
  };
}

export function playResult(
  data: Fields,
  owner: AllowedOwner,
  product: string | null,
  token: string,
  allowTest: boolean,
): StoreResult | null {
  if (!token) return null;
  if (product != null && !products.has(product)) return null;

  if (product != null && oneTimeProducts.has(product)) {
    const resolvedOwner = typeof data.obfuscatedExternalAccountId === "string"
      ? data.obfuscatedExternalAccountId.trim()
      : "";
    if (!resolvedOwner || !ownerMatches(resolvedOwner, owner)) return null;
    if ((data.purchaseType === 0 && !allowTest) ||
        (data.purchaseState !== 0 && data.purchaseState !== 1) ||
        (data.productId != null && data.productId !== product)) return null;
    const isActive = data.purchaseState === 0;
    return {
      source: "android",
      reference: token,
      product,
      active: isActive,
      expiry: null,
      owner: resolvedOwner,
      needsAcknowledge: isActive && data.acknowledgementState === 0,
      linkedPurchaseToken: null,
      autoRenewing: false,
    };
  }

  const extIds = fields(data.externalAccountIdentifiers);
  const resolvedOwner = typeof extIds.obfuscatedExternalAccountId === "string"
    ? extIds.obfuscatedExternalAccountId.trim()
    : "";
  if (!resolvedOwner || !ownerMatches(resolvedOwner, owner)) return null;
  if ((data.testPurchase != null && !allowTest) || !Array.isArray(data.lineItems)) return null;

  const lineItems = data.lineItems.map(fields);
  const item = product != null
    ? lineItems.find(line => line.productId === product)
    : lineItems.find(line => typeof line.productId === "string" && products.has(line.productId));
  const resolvedProduct = typeof item?.productId === "string" ? item.productId : "";
  if (!resolvedProduct || !products.has(resolvedProduct)) return null;

  const end = typeof item?.expiryTime === "string" ? Date.parse(item.expiryTime) : NaN;
  const state = data.subscriptionState;
  if (!Number.isFinite(end) || typeof state !== "string") return null;
  const entitled = ["ACTIVE", "IN_GRACE_PERIOD", "CANCELED"].some(s => state === "SUBSCRIPTION_STATE_" + s);
  if (!entitled && !["PAUSED", "ON_HOLD", "EXPIRED"].some(s => state === "SUBSCRIPTION_STATE_" + s)) return null;

  const isActive = entitled && end > Date.now();
  const linkedToken = typeof data.linkedPurchaseToken === "string" && data.linkedPurchaseToken.trim().length > 0
    ? data.linkedPurchaseToken.trim()
    : null;
  const autoRenew = fields(item?.autoRenewingPlan).autoRenewEnabled === true;

  return {
    source: "android",
    reference: token,
    product: resolvedProduct,
    active: isActive,
    expiry: new Date(end).toISOString(),
    owner: resolvedOwner,
    needsAcknowledge: isActive && data.acknowledgementState === "ACKNOWLEDGEMENT_STATE_PENDING",
    linkedPurchaseToken: linkedToken,
    autoRenewing: autoRenew,
  };
}

export function revenueCatResult(ent: Fields, owner: string, allowTest: boolean): StoreResult | null {
  const product = ent.product_identifier;
  if (typeof product !== "string" || !proProducts.has(product) || (!allowTest && ent.is_sandbox !== false)) return null;
  const end = typeof ent.expires_date === "string" ? Date.parse(ent.expires_date) : NaN;
  if (product !== lifetime && !Number.isFinite(end)) return null;
  return {
    source: "rc",
    reference: owner + ":" + product,
    product,
    active: product === lifetime || end > Date.now(),
    expiry: product === lifetime ? null : new Date(end).toISOString(),
    owner,
  };
}
