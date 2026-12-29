import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { defaultExchangeAppleAuthCode, handleStoreAppleToken } from "./handler.ts";

const env = (key: string) => Deno.env.get(key)?.trim() ?? "";

Deno.serve((req) =>
  handleStoreAppleToken(req, {
    getEnv: (key) => Deno.env.get(key),
    resolveUserId: async (authHeader) => {
      const client = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
        global: { headers: { Authorization: authHeader } },
      });
      const { data, error } = await client.auth.getUser();
      if (error || !data.user) return null;
      return data.user.id;
    },
    exchangeAuthCode: (params) => defaultExchangeAppleAuthCode(params),
    storeRefreshToken: async (userId, refreshToken) => {
      const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
      const { error } = await admin.rpc("service_store_apple_refresh_token", {
        p_user_id: userId,
        p_refresh_token: refreshToken,
      });
      return { ok: !error };
    },
  }),
);
