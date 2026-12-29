import { readJsonBodyWithLimit } from "../_shared/security.ts";

const MAX_APPLE_TOKEN_BODY_BYTES = 4 * 1024;
const APPLE_TOKEN_ENDPOINT = "https://appleid.apple.com/auth/token";

export interface StoreAppleTokenDeps {
  getEnv: (key: string) => string | undefined;
  resolveUserId: (authHeader: string) => Promise<string | null>;
  exchangeAuthCode: (params: {
    code: string;
    clientId: string;
    clientSecret: string;
  }) => Promise<string | null>;
  storeRefreshToken: (userId: string, refreshToken: string) => Promise<{ ok: boolean }>;
}

export async function defaultExchangeAppleAuthCode(params: {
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

export async function handleStoreAppleToken(
  req: Request,
  deps: StoreAppleTokenDeps,
): Promise<Response> {
  if (req.method !== "POST") {
    return Response.json({ error: "METHOD" }, { status: 405 });
  }
  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader.startsWith("Bearer ") || authHeader.slice(7).trim().length === 0) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const parsedBody = await readJsonBodyWithLimit(req, MAX_APPLE_TOKEN_BODY_BYTES);
  if (!parsedBody.ok) {
    return Response.json({ error: parsedBody.error }, { status: parsedBody.status });
  }
  const body = parsedBody.value && typeof parsedBody.value === "object" && !Array.isArray(parsedBody.value)
    ? parsedBody.value as Record<string, unknown>
    : null;
  const code = typeof body?.authorization_code === "string" ? body.authorization_code.trim() : "";
  if (!code || code.length > 2048) {
    return Response.json({ error: "BAD_AUTH_CODE" }, { status: 400 });
  }

  const userId = await deps.resolveUserId(authHeader).catch(() => null);
  if (!userId) {
    return Response.json({ error: "UNAUTHORIZED" }, { status: 401 });
  }

  const clientId = (deps.getEnv("APPLE_SIGNIN_CLIENT_ID") ?? deps.getEnv("APPLE_BUNDLE_ID") ?? "").trim();
  const clientSecret = (deps.getEnv("APPLE_SIGNIN_CLIENT_SECRET") ?? "").trim();
  if (!clientId || !clientSecret) {
    return Response.json({ ok: true, status: "skipped_unconfigured" });
  }

  const refreshToken = await deps.exchangeAuthCode({ code, clientId, clientSecret }).catch(() => null);
  if (!refreshToken) {
    return Response.json({ error: "APPLE_TOKEN_EXCHANGE_FAILED" }, { status: 502 });
  }

  const saved = await deps.storeRefreshToken(userId, refreshToken).catch(() => ({ ok: false }));
  if (!saved.ok) {
    return Response.json({ error: "STORE_FAILED" }, { status: 500 });
  }
  return Response.json({ ok: true, status: "stored" });
}
