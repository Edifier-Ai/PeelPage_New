import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";
import { ADMIN_COOKIE_NAME, verifyAdminSessionToken } from "@/lib/auth";

const MUTATING_METHODS = new Set(["POST", "PUT", "PATCH", "DELETE"]);

function extractOrigin(raw: string | undefined): string {
  const trimmed = (raw || "").trim();
  if (!trimmed) return "";
  try {
    return new URL(trimmed).origin;
  } catch {
    return "";
  }
}

// Compute CSP at request time so Cloud Run runtime env vars (SUPABASE_URL, PUBLIC_STORAGE_BASE_URL) apply without Docker build args.
function buildRuntimeCspHeader(): string {
  const supabaseOrigin = extractOrigin(process.env.SUPABASE_URL);
  const publicStorageOrigin = extractOrigin(process.env.PUBLIC_STORAGE_BASE_URL);
  const imgSrc = Array.from(
    new Set(["'self'", "data:", "blob:", supabaseOrigin, publicStorageOrigin].filter(Boolean))
  ).join(" ");
  return [
    "default-src 'self'",
    `img-src ${imgSrc}`,
    "style-src 'self' 'unsafe-inline'",
    "script-src 'self' 'unsafe-inline'",
    "font-src 'self' data:",
    "connect-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
    ...(process.env.NODE_ENV === "production" ? ["upgrade-insecure-requests"] : []),
  ].join("; ");
}

function withCsp(response: NextResponse): NextResponse {
  response.headers.set("Content-Security-Policy", buildRuntimeCspHeader());
  return response;
}

function resolveExpectedHost(request: NextRequest): string {
  const forwardedHost = request.headers.get("x-forwarded-host")?.split(",")[0]?.trim();
  const host = forwardedHost || request.headers.get("host")?.trim() || request.nextUrl.host;
  return host.toLowerCase();
}

function isSameOriginMutation(request: NextRequest): boolean {
  const fetchSite = (request.headers.get("sec-fetch-site") || "").trim().toLowerCase();
  if (fetchSite && fetchSite !== "same-origin" && fetchSite !== "none") {
    return false;
  }

  const expectedHost = resolveExpectedHost(request);
  const originHeader = (request.headers.get("origin") || "").trim();
  if (originHeader) {
    try {
      return new URL(originHeader).host.toLowerCase() === expectedHost;
    } catch {
      return false;
    }
  }

  const refererHeader = (request.headers.get("referer") || "").trim();
  if (refererHeader) {
    try {
      return new URL(refererHeader).host.toLowerCase() === expectedHost;
    } catch {
      return false;
    }
  }

  return true;
}

export async function middleware(request: NextRequest) {
  const pathname = request.nextUrl.pathname;
  if (
    pathname === "/icon.png" ||
    pathname === "/favicon.ico" ||
    pathname === "/api/health" ||
    pathname === "/api/monitor/check" ||
    pathname === "/api/monitor/budget-webhook"
  ) {
    return withCsp(NextResponse.next());
  }

  if (MUTATING_METHODS.has(request.method.toUpperCase()) && !isSameOriginMutation(request)) {
    return withCsp(NextResponse.json({ error: "Forbidden cross-origin request" }, { status: 403 }));
  }

  const token = request.cookies.get(ADMIN_COOKIE_NAME)?.value;
  const session = await verifyAdminSessionToken(token);
  const signedIn = session !== null;
  const login = pathname === "/login" || pathname.startsWith("/login/");
  const isApi = pathname.startsWith("/api/");

  if (!signedIn && isApi) {
    return withCsp(NextResponse.json({ error: "Unauthorized" }, { status: 401 }));
  }
  if (!signedIn && !login) {
    return withCsp(NextResponse.redirect(new URL("/login", request.url)));
  }
  if (signedIn && login) {
    return withCsp(NextResponse.redirect(new URL("/", request.url)));
  }
  return withCsp(NextResponse.next());
}

export const config = {
  matcher: ["/((?!_next/static|favicon\\.ico$|icon\\.png$).*)"],
};
