import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { handleRevenueCatWebhook } from "./handler.ts";

Deno.serve((req) =>
  handleRevenueCatWebhook(req, {
    getEnv: (key) => Deno.env.get(key),
    createRpcClient: (url, serviceRoleKey) => {
      const supabase = createClient(url, serviceRoleKey);
      return (fn, params) => supabase.rpc(fn, params);
    },
  }),
);
