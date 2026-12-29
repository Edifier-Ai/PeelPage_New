import { readJsonBodyWithLimit } from "../_shared/security.ts";

const MAX_DELETE_BODY_BYTES = 8 * 1024;
const APPLE_TOKEN_ENDPOINT = "https://appleid.apple.com/auth/token";
const APPLE_REVOKE_ENDPOINT = "https://appleid.apple.com/auth/revoke";

export interface DeleteAccountDeps {
  getEnv: (key: string) => string | undefined;
  resolveUserId: (authHeader: string) => Promise<string | null>;
  consumeAppleRefreshToken?: (userId: string) => Promise<string | null>;
  revokeAppleToken?: (params: {
    token: string;
    tokenTypeHint: "refresh_token" | "access_token";
    clientId: string;
    clientSecret: string;
  }) => Promise<boolean>;
  exchangeAppleAuthCode?: (params: {
    code: string;
    clientId: string;
    clientSecret: string;
  }) => Promise<string | null>;
  prepareDeletion: (userId: string) => Promise<{ ok: boolean }>;
  deleteAuthUser: (userId: string) => Promise<{ ok: boolean }>;
}

export async function defaultRevokeAppleToken(params: {
  token: string;
  tokenTypeHint: "refresh_token" | "access_token";
  clientId: string;
  clientSecret: string;
  fetcher?: typeof fetch;
}): Promise<boolean> {
  const fetcher = params.fetcher ?? fetch;
  const res = await fetcher(APPLE_REVOKE_ENDPOINT, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: params.clientId,
      client_secret: params.clientSecret,
      token: params.token,
      token_type_hint: params.tokenTypeHint,
    }),
    redirect: "error",
    signal: AbortSignal.timeout(9000),
  });
  return res.ok;
}

export async function defaultExchangeAppleCodeForDelete(params: {
  code: string;
  clientId: string;
  clientSecret: string;
  fetcher?: typeof fetch;
}): Promise<string | null> {
  const fetcher = params.fetcher ?? fetch;
  const res = await fetcher(APPLE_TOKEN_ENDPOINT, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded", Accept: "application/json" },
    body: new URLSearchParams({
      client_id: params.clientId,
      client_secret: params.clientSecret,
      code: params.code,
      grant_type: "authorization_code",
    }),
    redirect: "error",
    signal: AbortSignal.timeout(9000),
  });
  if (!res.ok) return null;
  const json = await res.json().catch(() => null);
  const refresh = typeof json?.refresh_token === "string" ? json.refresh_token.trim() : "";
  return refresh || null;
}

export async function handleDeleteAccount(
  req: Request,
  deps: DeleteAccountDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    return Response.json({ error: "METHOD" }, { status: 405 });
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ") || authHeader.slice(7).trim().length === 0) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const supabaseUrl = (deps.getEnv("SUPABASE_URL") ?? "").trim();
  const anonKey = (deps.getEnv("SUPABASE_ANON_KEY") ?? "").trim();
  const serviceRoleKey = (deps.getEnv("SUPABASE_SERVICE_ROLE_KEY") ?? "").trim();
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return Response.json({ error: "SERVER_MISCONFIGURED" }, { status: 500 });
  }

  const parsedBody = await readJsonBodyWithLimit(req, MAX_DELETE_BODY_BYTES);
  if (!parsedBody.ok) {
    return Response.json(
      { error: parsedBody.status === 413 ? "PAYLOAD_TOO_LARGE" : "CONFIRMATION_REQUIRED" },
      { status: parsedBody.status },
    );
  }
  const body = parsedBody.value && typeof parsedBody.value === "object" && !Array.isArray(parsedBody.value)
    ? parsedBody.value as Record<string, unknown>
    : null;
  if (!body || body.confirm !== true) {
    return Response.json({ error: "CONFIRMATION_REQUIRED" }, { status: 400 });
  }

  const userId = await deps.resolveUserId(authHeader).catch(() => null);
  if (!userId) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  let appleRevoked = false;
  const appleClientId = (
    deps.getEnv("APPLE_SIGNIN_CLIENT_ID") ??
    deps.getEnv("GOTRUE_EXTERNAL_APPLE_CLIENT_ID") ??
    deps.getEnv("APPLE_BUNDLE_ID") ??
    ""
  ).trim();
  const appleClientSecret = (
    deps.getEnv("APPLE_SIGNIN_CLIENT_SECRET") ??
    deps.getEnv("GOTRUE_EXTERNAL_APPLE_SECRET") ??
    ""
  ).trim();
  const freshAuthCode = typeof body.apple_authorization_code === "string" ? body.apple_authorization_code.trim() : "";

  if (appleClientId && appleClientSecret && deps.revokeAppleToken) {
    let refreshToken = deps.consumeAppleRefreshToken
      ? await deps.consumeAppleRefreshToken(userId).catch(() => null)
      : null;
    if (!refreshToken && freshAuthCode && deps.exchangeAppleAuthCode) {
      refreshToken = await deps.exchangeAppleAuthCode({
        code: freshAuthCode,
        clientId: appleClientId,
        clientSecret: appleClientSecret,
      }).catch(() => null);
    }
    if (refreshToken) {
      appleRevoked = await deps.revokeAppleToken({
        token: refreshToken,
        tokenTypeHint: "refresh_token",
        clientId: appleClientId,
        clientSecret: appleClientSecret,
      }).catch(() => false);
    }
  }

  try {
    const prepared = await deps.prepareDeletion(userId);
    if (!prepared.ok) {
      return Response.json({ error: "DELETE_PREPARE_FAILED" }, { status: 500 });
    }
    const deletedAuth = await deps.deleteAuthUser(userId);
    if (!deletedAuth.ok) {
      return Response.json({ error: "DELETE_AUTH_FAILED" }, { status: 500 });
    }
    return Response.json(appleRevoked ? { ok: true, status: "deleted", apple_revoked: true } : { ok: true, status: "deleted" });
  } catch {
    return Response.json({ error: "DELETE_ACCOUNT_FAILED" }, { status: 500 });
  }
}
