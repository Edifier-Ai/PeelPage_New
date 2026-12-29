import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import {
  defaultExchangeAppleCodeForDelete,
  defaultRevokeAppleToken,
  handleDeleteAccount,
} from "./handler.ts";

const env = (key: string) => Deno.env.get(key)?.trim() ?? "";

Deno.serve((req) =>
  handleDeleteAccount(req, {
    getEnv: (key) => Deno.env.get(key),
    resolveUserId: async (authHeader) => {
      const client = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
        global: { headers: { Authorization: authHeader } },
      });
      const { data, error } = await client.auth.getUser();
      if (error || !data.user) return null;
      return data.user.id;
    },
    consumeAppleRefreshToken: async (userId) => {
      const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
      const { data, error } = await admin.rpc("service_consume_apple_refresh_token", {
        p_user_id: userId,
      });
      if (error || !data || typeof data !== "object") return null;
      const tok = (data as Record<string, unknown>).refresh_token;
      return typeof tok === "string" && tok.trim().length > 0 ? tok.trim() : null;
    },
    exchangeAppleAuthCode: (params) => defaultExchangeAppleCodeForDelete(params),
    revokeAppleToken: (params) => defaultRevokeAppleToken(params),
    prepareDeletion: async (userId) => {
      const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
      const { error } = await admin.rpc("service_prepare_account_deletion", {
        p_user_id: userId,
      });
      return { ok: !error };
    },
    deleteAuthUser: async (userId) => {
      const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"));
      const { error } = await admin.auth.admin.deleteUser(userId);
      return { ok: !error };
    },
  }),
);
