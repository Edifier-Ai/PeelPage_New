import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  claimActionIdempotencyKey,
  clearLoginFailures,
  createAdminSessionToken,
  getSessionCookieSecure,
  isLoginRateLimited,
  isValidIdempotencyKey,
  recordLoginFailure,
  releaseActionIdempotencyKey,
  resetSessionSecretWarnings,
  resolveClientKeyFromHeaders,
  resolveSessionSecret,
  verifyAdminSessionToken,
} from "@/lib/auth";
import {
  auditActionLabel,
  buildItemsPath,
  formatLedgerNote,
  normalizeShopItemKindFilter,
  reasonLabel,
} from "@/lib/types";

const ORIGINAL_ENV = { ...process.env };

describe("auth security hardening", () => {
  beforeEach(() => {
    process.env = { ...ORIGINAL_ENV };
    resetSessionSecretWarnings();
  });

  afterEach(() => {
    vi.unstubAllEnvs();
    process.env = { ...ORIGINAL_ENV };
    vi.restoreAllMocks();
  });

  describe("resolveClientKeyFromHeaders", () => {
    it("ignores spoofed X-Forwarded-For and X-Real-IP when ADMIN_TRUST_PROXY is disabled", () => {
      const headersA = new Headers({
        "x-forwarded-for": "1.2.3.4, 5.6.7.8",
        "x-real-ip": "9.9.9.9",
      });
      const headersB = new Headers({
        "x-forwarded-for": "203.0.113.99",
        "x-real-ip": "198.51.100.42",
      });
      expect(resolveClientKeyFromHeaders(headersA, {})).toBe("direct");
      expect(resolveClientKeyFromHeaders(headersB, { ADMIN_TRUST_PROXY: "false" })).toBe("direct");
    });

    it("extracts rightmost untrusted hop when ADMIN_TRUST_PROXY is enabled", () => {
      const headers = new Headers({
        "x-forwarded-for": "198.51.100.1, 203.0.113.55",
      });
      expect(resolveClientKeyFromHeaders(headers, { ADMIN_TRUST_PROXY: "true" })).toBe("203.0.113.55");
      expect(
        resolveClientKeyFromHeaders(headers, {
          ADMIN_TRUST_PROXY: "1",
          ADMIN_TRUSTED_PROXY_HOPS: "2",
        })
      ).toBe("198.51.100.1");
    });

    it("clamps hop index and falls back to x-real-ip then direct when proxy trust is enabled", () => {
      const multiHop = new Headers({ "x-forwarded-for": "198.51.100.7, 10.0.0.1" });
      expect(
        resolveClientKeyFromHeaders(multiHop, {
          ADMIN_TRUST_PROXY: "true",
          ADMIN_TRUSTED_PROXY_HOPS: "5",
        })
      ).toBe("198.51.100.7");

      const realIpOnly = new Headers({ "x-real-ip": "203.0.113.77" });
      expect(resolveClientKeyFromHeaders(realIpOnly, { ADMIN_TRUST_PROXY: "true" })).toBe("203.0.113.77");

      expect(resolveClientKeyFromHeaders(new Headers(), { ADMIN_TRUST_PROXY: "true" })).toBe("direct");
    });

    it("falls back to 1 trusted hop when ADMIN_TRUSTED_PROXY_HOPS is malformed (e.g. 2abc)", () => {
      const headers = new Headers({
        "x-forwarded-for": "198.51.100.1, 203.0.113.55",
      });
      for (const badHops of ["2abc", "0", "-3", "1.5", "   "]) {
        expect(
          resolveClientKeyFromHeaders(headers, {
            ADMIN_TRUST_PROXY: "true",
            ADMIN_TRUSTED_PROXY_HOPS: badHops,
          })
        ).toBe("203.0.113.55");
      }
    });
  });

  describe("login rate limiting", () => {
    it("blocks after 5 failures within the window and resets on clear or expiry", () => {
      const key = `rate-test-${crypto.randomUUID()}`;
      const baseNow = 1_700_000_000_000;
      for (let i = 0; i < 4; i += 1) {
        recordLoginFailure(key, baseNow + i * 1000);
        expect(isLoginRateLimited(key, baseNow + i * 1000)).toBe(false);
      }
      recordLoginFailure(key, baseNow + 5000);
      expect(isLoginRateLimited(key, baseNow + 6000)).toBe(true);
      expect(isLoginRateLimited(key, baseNow + 10 * 60 * 1000 + 1)).toBe(false);

      for (let i = 0; i < 5; i += 1) {
        recordLoginFailure(key, baseNow + 20_000_000);
      }
      expect(isLoginRateLimited(key, baseNow + 20_000_000)).toBe(true);
      clearLoginFailures(key);
      expect(isLoginRateLimited(key, baseNow + 20_000_000)).toBe(false);
    });
  });

  describe("strict idempotency keys", () => {
    it("rejects empty, whitespace, too-short, too-long, and malformed keys", () => {
      expect(isValidIdempotencyKey("")).toBe(false);
      expect(isValidIdempotencyKey("   ")).toBe(false);
      expect(isValidIdempotencyKey("short77")).toBe(false);
      expect(isValidIdempotencyKey("a".repeat(129))).toBe(false);
      expect(isValidIdempotencyKey("bad key with spaces")).toBe(false);
      expect(isValidIdempotencyKey("bad!key@value#")).toBe(false);
      expect(isValidIdempotencyKey(null)).toBe(false);

      const now = 1_700_000_000_000;
      expect(claimActionIdempotencyKey("scope_invalid", "", now)).toBe(false);
      expect(claimActionIdempotencyKey("scope_invalid", "   ", now)).toBe(false);
      expect(claimActionIdempotencyKey("scope_invalid", "1234567", now)).toBe(false);
    });

    it("claims valid keys once per scope within TTL and rejects replays", () => {
      const now = 1_700_000_000_000;
      const nonce = crypto.randomUUID();
      expect(isValidIdempotencyKey(nonce)).toBe(true);
      expect(claimActionIdempotencyKey("adjust_fish", nonce, now)).toBe(true);
      expect(claimActionIdempotencyKey("adjust_fish", nonce, now + 1000)).toBe(false);
      expect(claimActionIdempotencyKey("grant_pack", nonce, now + 1000)).toBe(true);
      expect(claimActionIdempotencyKey("adjust_fish", nonce, now + 10 * 60 * 1000 + 1)).toBe(true);
    });

    it("releases a claimed idempotency key cleanly only for the target scope", () => {
      const now = 1_700_000_000_000;
      const nonce = crypto.randomUUID();
      expect(claimActionIdempotencyKey("adjust_fish", nonce, now)).toBe(true);
      expect(claimActionIdempotencyKey("grant_pack", nonce, now)).toBe(true);
      expect(claimActionIdempotencyKey("adjust_fish", nonce, now + 500)).toBe(false);

      releaseActionIdempotencyKey("adjust_fish", nonce);
      expect(claimActionIdempotencyKey("adjust_fish", nonce, now + 500)).toBe(true);
      expect(claimActionIdempotencyKey("grant_pack", nonce, now + 500)).toBe(false);
    });
  });

  describe("ADMIN_SESSION_SECRET separation and production guards", () => {
    it("uses dedicated ADMIN_SESSION_SECRET cleanly with zero warnings", async () => {
      const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});
      vi.stubEnv("NODE_ENV", "production");
      process.env.ADMIN_PASSWORD = "super-password-1";
      process.env.ADMIN_SESSION_SECRET = "dedicated-random-session-secret-xyz";

      expect(resolveSessionSecret(process.env)).toBe("dedicated-random-session-secret-xyz");
      expect(warnSpy).not.toHaveBeenCalled();

      const token = await createAdminSessionToken("admin@peelpage.app");
      const verified = await verifyAdminSessionToken(token);
      expect(verified?.sub).toBe("admin@peelpage.app");
    });

    it("refuses to sign or verify in production when ADMIN_PASSWORD is set without ADMIN_SESSION_SECRET", async () => {
      const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});
      vi.stubEnv("NODE_ENV", "production");
      process.env.ADMIN_PASSWORD = "prod-password-only";
      delete process.env.ADMIN_SESSION_SECRET;
      delete process.env.SUPABASE_URL;
      delete process.env.SUPABASE_SERVICE_ROLE_KEY;

      expect(resolveSessionSecret(process.env)).toBe("");
      expect(warnSpy).toHaveBeenCalledTimes(1);
      await expect(createAdminSessionToken("admin@peelpage.app")).rejects.toThrow(
        /ADMIN_SESSION_SECRET/
      );
      expect(await verifyAdminSessionToken("abc.def")).toBeNull();
    });

    it("refuses to sign in production when Supabase is configured without ADMIN_SESSION_SECRET", () => {
      const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});
      const secret = resolveSessionSecret({
        NODE_ENV: "production",
        SUPABASE_URL: "https://example.supabase.co",
        SUPABASE_SERVICE_ROLE_KEY: "service-role-key",
      });
      expect(secret).toBe("");
      expect(warnSpy).toHaveBeenCalledTimes(1);
    });

    it("refuses to sign in production when ADMIN_SESSION_SECRET equals ADMIN_PASSWORD", async () => {
      const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});
      vi.stubEnv("NODE_ENV", "production");
      process.env.ADMIN_PASSWORD = "same-value-secret";
      process.env.ADMIN_SESSION_SECRET = "same-value-secret";

      expect(resolveSessionSecret(process.env)).toBe("");
      expect(warnSpy).toHaveBeenCalledTimes(1);
      await expect(createAdminSessionToken("admin@peelpage.app")).rejects.toThrow(
        /ADMIN_SESSION_SECRET/
      );
    });

    it("fails closed in production when ADMIN_SESSION_SECRET is unset even if ADMIN_PASSWORD and Supabase are unset", async () => {
      const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});

      // Mint a valid token using the dev fallback secret in development mode
      vi.stubEnv("NODE_ENV", "development");
      delete process.env.ADMIN_SESSION_SECRET;
      delete process.env.ADMIN_PASSWORD;
      delete process.env.SUPABASE_URL;
      delete process.env.SUPABASE_SERVICE_ROLE_KEY;
      const forgedDevToken = await createAdminSessionToken("attacker@evil.example");
      expect(await verifyAdminSessionToken(forgedDevToken)).not.toBeNull();

      // In production without ADMIN_SESSION_SECRET, resolveSessionSecret MUST return ""
      // and forged dev-secret cookies MUST be rejected
      resetSessionSecretWarnings();
      warnSpy.mockClear();
      vi.stubEnv("NODE_ENV", "production");
      expect(resolveSessionSecret({ NODE_ENV: "production" })).toBe("");
      expect(
        resolveSessionSecret({ NODE_ENV: "production", ADMIN_ALLOW_LOCAL_STORE: "1" })
      ).toBe("");
      expect(warnSpy).toHaveBeenCalledTimes(1);
      expect(await verifyAdminSessionToken(forgedDevToken)).toBeNull();
      await expect(createAdminSessionToken("admin@peelpage.app")).rejects.toThrow(
        /ADMIN_SESSION_SECRET/
      );
    });

    it("warns loudly and uses dev fallback only in non-production environments", () => {
      const warnSpy = vi.spyOn(console, "warn").mockImplementation(() => {});
      const secretDevEmpty = resolveSessionSecret({ NODE_ENV: "development" });
      expect(secretDevEmpty).toBe("peelpage-dev-admin-session-secret");

      resetSessionSecretWarnings();
      const secretUnset = resolveSessionSecret({
        NODE_ENV: "development",
        ADMIN_PASSWORD: "dev-password-123",
      });
      expect(secretUnset).toBe("peelpage-dev-admin-session-secret");
      expect(secretUnset).not.toBe("dev-password-123");

      resetSessionSecretWarnings();
      const secretSame = resolveSessionSecret({
        NODE_ENV: "development",
        ADMIN_PASSWORD: "dev-password-123",
        ADMIN_SESSION_SECRET: "dev-password-123",
      });
      expect(secretSame).toBe("peelpage-dev-admin-session-secret");
      expect(secretSame).not.toBe("dev-password-123");
      expect(warnSpy).toHaveBeenCalledTimes(3);
    });

    it("guards session cookie Secure flag in production unless explicit local store opt-in is active", () => {
      expect(getSessionCookieSecure({ NODE_ENV: "production" })).toBe(true);
      expect(
        getSessionCookieSecure({ NODE_ENV: "production", ADMIN_COOKIE_SECURE: "false" })
      ).toBe(true);
      expect(
        getSessionCookieSecure({
          NODE_ENV: "production",
          ADMIN_ALLOW_LOCAL_STORE: "1",
          ADMIN_COOKIE_SECURE: "false",
        })
      ).toBe(false);
      expect(getSessionCookieSecure({ NODE_ENV: "development" })).toBe(false);
    });
  });

  describe("/items ?kind= filter path helper", () => {
    it("accepts only allowlisted ShopItemKind values and strips invalid/injected inputs", () => {
      expect(normalizeShopItemKindFilter("food")).toBe("food");
      expect(normalizeShopItemKindFilter(" decor ")).toBe("decor");
      expect(normalizeShopItemKindFilter("all")).toBeNull();
      expect(normalizeShopItemKindFilter("food&evil=1")).toBeNull();
      expect(normalizeShopItemKindFilter("../packs")).toBeNull();
      expect(normalizeShopItemKindFilter(null)).toBeNull();

      expect(buildItemsPath("food", { saved: "1" })).toBe("/items?kind=food&saved=1");
      expect(buildItemsPath("food", { error: "bad" })).toBe("/items?kind=food&error=bad");
      expect(buildItemsPath("invalid&x=1", { saved: "1" })).toBe("/items?saved=1");
      expect(buildItemsPath(undefined)).toBe("/items");
    });
  });

  describe("prototype-safe label & note lookups", () => {
    it("never resolves Object.prototype properties for __proto__, constructor, or toString", () => {
      for (const protoKey of ["__proto__", "constructor", "toString", "valueOf"]) {
        expect(auditActionLabel(protoKey)).toBe("后台操作");
        expect(typeof auditActionLabel(protoKey)).toBe("string");

        expect(reasonLabel(protoKey)).toBe("自定义规则");
        expect(typeof reasonLabel(protoKey)).toBe("string");

        expect(formatLedgerNote(protoKey)).toBe(protoKey);
        expect(typeof formatLedgerNote(protoKey)).toBe("string");
      }

      expect(auditActionLabel("update_pack")).toBe("更新贴纸包");
      expect(reasonLabel("admin_adjust")).toBe("客服调账");
      expect(formatLedgerNote("duplicate")).toBe("重复返还");
    });
  });
});
