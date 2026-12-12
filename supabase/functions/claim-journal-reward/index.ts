import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import { handleClaimJournalReward } from "./handler.ts";

Deno.serve((req) =>
  handleClaimJournalReward(req, {
    getEnv: (key) => Deno.env.get(key),
    createRpcClient: (url, anonKey, authHeader) => {
      const supabase = createClient(url, anonKey, {
        global: { headers: { Authorization: authHeader } },
      });
      return (fn, params) => supabase.rpc(fn, params);
    },
  }),
);
