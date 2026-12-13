import { NextResponse } from "next/server";
import type { NextRequest } from "next/server";
import { ADMIN_COOKIE_NAME, verifyAdminSessionToken } from "@/lib/auth";

export async function middleware(request: NextRequest) {
  const pathname = request.nextUrl.pathname;
  if (pathname === "/icon.png" || pathname === "/favicon.ico") {
    return NextResponse.next();
  }
  const token = request.cookies.get(ADMIN_COOKIE_NAME)?.value;
  const session = await verifyAdminSessionToken(token);
  const signedIn = session !== null;
  const login = pathname === "/login" || pathname.startsWith("/login/");
  const isApi = pathname.startsWith("/api/");

  if (!signedIn && isApi) {
    return NextResponse.json({ error: "Unauthorized" }, { status: 401 });
  }
  if (!signedIn && !login) {
    return NextResponse.redirect(new URL("/login", request.url));
  }
  if (signedIn && login) {
    return NextResponse.redirect(new URL("/packs", request.url));
  }
  return NextResponse.next();
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon\\.ico$|icon\\.png$).*)"],
};
