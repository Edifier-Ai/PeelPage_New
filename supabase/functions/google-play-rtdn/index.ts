import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.10.0";
import {
  acknowledgeGooglePlayPurchase,
  fetchGooglePlayAccessToken,
  lookupGooglePlayPurchase,
} from "../verify-pro-receipt/play.ts";
import { handleGooglePlayRtdn } from "./handler.ts";

const googleJwks = createRemoteJWKSet(new URL("https://www.googleapis.com/oauth2/v3/certs"));

async function verifyGoogleOidc(
  bearerToken: string,
  audience: string,
  expectedEmail: string,
): Promise<boolean> {
  // Never accept arbitrary Google OIDC tokens without pinning the Pub/Sub service account email.
  if (!expectedEmail) {
    return false;
  }
  const { payload } = await jwtVerify(bearerToken, googleJwks, {
    issuer: ["https://accounts.google.com", "accounts.google.com"],
    audience,
  });
  return payload.email === expectedEmail && payload.email_verified === true;
}

Deno.serve((req) =>
  handleGooglePlayRtdn(req, {
    getEnv: (key) => Deno.env.get(key),
    verifyOidcBearer: verifyGoogleOidc,
    lookupPlayPurchase: async ({ packageName, productId, purchaseToken, isLifetime }) => {
      const saJson = Deno.env.get("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON")?.trim() ?? "";
      if (!saJson) return null;
      const accessToken = await fetchGooglePlayAccessToken(saJson);
      return await lookupGooglePlayPurchase(accessToken, packageName, productId, purchaseToken, isLifetime);
    },
    acknowledgePlayPurchase: async ({ packageName, productId, purchaseToken, isLifetime }) => {
      const saJson = Deno.env.get("GOOGLE_PLAY_SERVICE_ACCOUNT_JSON")?.trim() ?? "";
      if (!saJson) return false;
      const accessToken = await fetchGooglePlayAccessToken(saJson);
      return await acknowledgeGooglePlayPurchase(accessToken, packageName, productId, purchaseToken, isLifetime);
    },
    createRpcClient: (url, serviceRoleKey) => {
      const supabase = createClient(url, serviceRoleKey);
      return (fn, params) => supabase.rpc(fn, params);
    },
  }),
);
