export const lifetime = "peelpage.pro.lifetime";
export const products = new Set([lifetime, ...["weekly", "monthly", "annual", "yearly"].map(p => "peelpage.pro." + p)]);

export type StoreResult = {
  source: "ios" | "android" | "rc";
  reference: string;
  product: string;
  active: boolean;
  expiry: string | null;
};

type Fields = Record<string, unknown>;
function fields(value: unknown): Fields {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Fields : {};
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

export function appleResult(tx: Fields, owner: string, product: string, id: string,
                            bundle: string, environment: string): StoreResult | null {
  if (!products.has(product) || tx.productId !== product || tx.transactionId !== id ||
      tx.bundleId !== bundle || tx.environment !== environment ||
      typeof tx.appAccountToken !== "string" || tx.appAccountToken.toLowerCase() !== owner.toLowerCase()) return null;
  const permanent = product === lifetime;
  if (permanent ? tx.type !== "Non-Consumable" : tx.type !== "Auto-Renewable Subscription") return null;
  const end = typeof tx.expiresDate === "number" ? tx.expiresDate : NaN;
  if (!permanent && !Number.isFinite(end)) return null;
  return { source: "ios", reference: id, product,
    active: tx.revocationDate == null && tx.isUpgraded !== true && (permanent || end > Date.now()),
    expiry: permanent ? null : new Date(end).toISOString() };
}

export function playResult(data: Fields, owner: string, product: string, token: string,
                           allowTest: boolean): StoreResult | null {
  if (!products.has(product) || !token) return null;
  if (product === lifetime) {
    if (data.obfuscatedExternalAccountId !== owner || (data.purchaseType === 0 && !allowTest) ||
        (data.purchaseState !== 0 && data.purchaseState !== 1) ||
        (data.productId != null && data.productId !== product)) return null;
    return { source: "android", reference: token, product, active: data.purchaseState === 0, expiry: null };
  }
  if (fields(data.externalAccountIdentifiers).obfuscatedExternalAccountId !== owner ||
      (data.testPurchase != null && !allowTest) || !Array.isArray(data.lineItems)) return null;
  const item = data.lineItems.map(fields).find(line => line.productId === product);
  const end = typeof item?.expiryTime === "string" ? Date.parse(item.expiryTime) : NaN;
  const state = data.subscriptionState;
  if (!Number.isFinite(end) || typeof state !== "string") return null;
  const entitled = ["ACTIVE", "IN_GRACE_PERIOD", "CANCELED"].some(s => state === "SUBSCRIPTION_STATE_" + s);
  if (!entitled && !["PAUSED", "ON_HOLD", "EXPIRED"].some(s => state === "SUBSCRIPTION_STATE_" + s)) return null;
  return { source: "android", reference: token, product, active: entitled && end > Date.now(),
    expiry: new Date(end).toISOString() };
}

export function revenueCatResult(ent: Fields, owner: string, allowTest: boolean): StoreResult | null {
  const product = ent.product_identifier;
  if (typeof product !== "string" || !products.has(product) || (!allowTest && ent.is_sandbox !== false)) return null;
  const end = typeof ent.expires_date === "string" ? Date.parse(ent.expires_date) : NaN;
  if (product !== lifetime && !Number.isFinite(end)) return null;
  return { source: "rc", reference: owner + ":" + product, product,
    active: product === lifetime || end > Date.now(), expiry: product === lifetime ? null : new Date(end).toISOString() };
}
