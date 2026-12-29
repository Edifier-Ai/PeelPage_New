import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { compactVerify, importX509 } from "npm:jose@5.10.0";
import {
  derBase64ToPem,
  lookupAppleSubscriptionStatus,
  lookupAppleTransaction,
  verifyAppleX5cChainRoot,
} from "../verify-pro-receipt/apple.ts";
import { handleAppleAppStoreNotification } from "./handler.ts";

async function verifyAppleJws(jws: string): Promise<boolean> {
  const chain = await verifyAppleX5cChainRoot(jws);
  if (!chain.ok || !chain.x5c || chain.x5c.length < 2) return false;
  try {
    const leafPem = derBase64ToPem(chain.x5c[0]);
    const leafKey = await importX509(leafPem, "ES256");
    await compactVerify(jws, leafKey, { algorithms: ["ES256"] });
    return true;
  } catch {
    return false;
  }
}

Deno.serve(async (req) => {
  return await handleAppleAppStoreNotification(req, {
    getEnv: (key) => Deno.env.get(key),
    verifySignedPayload: verifyAppleJws,
    lookupTransaction: lookupAppleTransaction,
    lookupSubscriptionStatus: lookupAppleSubscriptionStatus,
    createRpcClient: (url, serviceRoleKey) => {
      const admin = createClient(url, serviceRoleKey);
      return (fn, params) => admin.rpc(fn, params);
    },
  });
});
