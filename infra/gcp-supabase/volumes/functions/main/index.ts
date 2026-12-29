import { jwtVerify } from "npm:jose@5.10.0";

// Keep per-function JWT gate aligned with supabase/config.toml.
const FUNCTIONS_REQUIRING_SUPABASE_JWT = new Set([
  "claim-journal-reward",
  "verify-pro-receipt",
  "delete-account",
  "store-apple-token",
]);

// Principle of least privilege: pass only the env vars required by each function.
const FUNCTION_ENV_ALLOWLIST: Record<string, readonly string[]> = {
  "claim-journal-reward": [
    "SUPABASE_URL",
    "SUPABASE_ANON_KEY",
  ],
  "delete-account": [
    "SUPABASE_URL",
    "SUPABASE_ANON_KEY",
    "SUPABASE_SERVICE_ROLE_KEY",
    "APPLE_BUNDLE_ID",
    "APPLE_SIGNIN_CLIENT_ID",
    "APPLE_SIGNIN_CLIENT_SECRET",
    "GOTRUE_EXTERNAL_APPLE_CLIENT_ID",
    "GOTRUE_EXTERNAL_APPLE_SECRET",
  ],
  "store-apple-token": [
    "SUPABASE_URL",
    "SUPABASE_ANON_KEY",
    "SUPABASE_SERVICE_ROLE_KEY",
    "APPLE_BUNDLE_ID",
    "APPLE_SIGNIN_CLIENT_ID",
    "APPLE_SIGNIN_CLIENT_SECRET",
    "GOTRUE_EXTERNAL_APPLE_CLIENT_ID",
    "GOTRUE_EXTERNAL_APPLE_SECRET",
  ],
  "verify-pro-receipt": [
    "SUPABASE_URL",
    "SUPABASE_ANON_KEY",
    "SUPABASE_SERVICE_ROLE_KEY",
    "GOOGLE_PLAY_SERVICE_ACCOUNT_JSON",
    "APPLE_APP_STORE_ISSUER_ID",
    "APPLE_APP_STORE_KEY_ID",
    "APPLE_APP_STORE_PRIVATE_KEY",
    "APPLE_APP_STORE_SERVER_API_BEARER",
    "APPLE_BUNDLE_ID",
    "ALLOW_APPLE_SANDBOX_FALLBACK",
    "REVENUECAT_SECRET_API_KEY",
    "REVENUECAT_PRO_ENTITLEMENT_ID",
    "ALLOW_STORE_TEST_PURCHASES",
  ],
  "google-play-rtdn": [
    "SUPABASE_URL",
    "SUPABASE_SERVICE_ROLE_KEY",
    "GOOGLE_PLAY_SERVICE_ACCOUNT_JSON",
    "GOOGLE_PLAY_RTDN_AUDIENCE",
    "GOOGLE_PLAY_RTDN_SERVICE_ACCOUNT_EMAIL",
    "GOOGLE_PLAY_RTDN_TOKEN",
    "ALLOW_STORE_TEST_PURCHASES",
  ],
  "apple-app-store-notifications": [
    "SUPABASE_URL",
    "SUPABASE_SERVICE_ROLE_KEY",
    "APPLE_APP_STORE_ISSUER_ID",
    "APPLE_APP_STORE_KEY_ID",
    "APPLE_APP_STORE_PRIVATE_KEY",
    "APPLE_APP_STORE_SERVER_API_BEARER",
    "APPLE_BUNDLE_ID",
    "ALLOW_APPLE_SANDBOX_FALLBACK",
    "ALLOW_STORE_TEST_PURCHASES",
  ],
  "revenuecat-webhook": [
    "SUPABASE_URL",
    "SUPABASE_SERVICE_ROLE_KEY",
    "REVENUECAT_WEBHOOK_SECRET",
    "ALLOW_STORE_TEST_PURCHASES",
  ],
};

const ALLOWED_FUNCTIONS = new Set(Object.keys(FUNCTION_ENV_ALLOWLIST));

const jwtSecretValue = Deno.env.get("JWT_SECRET")?.trim() ?? "";
const jwtKey = jwtSecretValue ? new TextEncoder().encode(jwtSecretValue) : null;

async function hasValidSupabaseJwt(req: Request): Promise<boolean> {
  if (!jwtKey) return false;
  const authHeader = req.headers.get("authorization") ?? "";
  if (!authHeader.startsWith("Bearer ")) return false;
  const token = authHeader.slice(7).trim();
  if (!token) return false;
  try {
    const { payload } = await jwtVerify(token, jwtKey, {
      algorithms: ["HS256"],
      audience: "authenticated",
    });
    // Reject static public ANON_KEY tokens; require a real authenticated user JWT with sub.
    return payload.role === "authenticated" && typeof payload.sub === "string" && payload.sub.length > 0;
  } catch {
    return false;
  }
}

function buildScopedEnvVars(serviceName: string): [string, string][] {
  const keys = FUNCTION_ENV_ALLOWLIST[serviceName] ?? [];
  const entries: [string, string][] = [];
  for (const key of keys) {
    const value = Deno.env.get(key);
    if (value !== undefined) {
      entries.push([key, value]);
    }
  }
  return entries;
}

Deno.serve(async (req: Request) => {
  const url = new URL(req.url);
  const segments = url.pathname.split("/").filter(Boolean);

  if (segments.length === 0 || segments[0] === "_health") {
    return Response.json({ status: "ok" });
  }

  const serviceName = segments[0];
  if (!ALLOWED_FUNCTIONS.has(serviceName)) {
    return Response.json({ error: "FUNCTION_NOT_FOUND" }, { status: 404 });
  }

  if (FUNCTIONS_REQUIRING_SUPABASE_JWT.has(serviceName) && req.method !== "OPTIONS") {
    const ok = await hasValidSupabaseJwt(req);
    if (!ok) {
      return Response.json({ error: "INVALID_JWT" }, { status: 401 });
    }
  }

  const servicePath = `/home/deno/functions/${serviceName}`;
  const envVars = buildScopedEnvVars(serviceName);

  try {
    // @ts-expect-error EdgeRuntime is injected by supabase/edge-runtime
    const worker = await EdgeRuntime.userWorkers.create({
      servicePath,
      memoryLimitMb: 150,
      workerTimeoutMs: 60_000,
      noModuleCache: false,
      envVars,
      forceCreate: false,
    });
    return await worker.fetch(req);
  } catch (err) {
    console.error(`[edge-main] Failed to invoke ${serviceName}:`, err);
    return Response.json({ error: "EDGE_WORKER_ERROR" }, { status: 500 });
  }
});
