#!/usr/bin/env bash
set -euo pipefail

# Switch local gitignored Android, iOS, and Admin config files to the self-hosted GCP Supabase endpoint.
# Usage:
#   SUPABASE_URL="https://api-peelpage.poyocraft.com" \
#   SUPABASE_ANON_KEY="<ANON_KEY>" \
#   SUPABASE_SERVICE_ROLE_KEY="<SERVICE_ROLE_KEY>" \
#   bash infra/gcp-supabase/scripts/switch-client-endpoints.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../.." && pwd)"

SUPABASE_URL="${SUPABASE_URL:-https://api-peelpage.poyocraft.com}"
SUPABASE_ANON_KEY="${SUPABASE_ANON_KEY:-}"
SUPABASE_SERVICE_ROLE_KEY="${SUPABASE_SERVICE_ROLE_KEY:-}"

if [[ -z "${SUPABASE_ANON_KEY}" ]]; then
  echo "Error: SUPABASE_ANON_KEY is required." >&2
  exit 1
fi

ANDROID_CFG="${REPO_ROOT}/android/core/data/src/main/assets/supabase.json"
IOS_CFG="${REPO_ROOT}/ios/PenguinJournal/PenguinJournal/Supabase.plist"
ADMIN_ENV="${REPO_ROOT}/admin/.env.local"

python3 - "${ANDROID_CFG}" "${IOS_CFG}" "${SUPABASE_URL}" "${SUPABASE_ANON_KEY}" <<'PY'
import json
import pathlib
import plistlib
import sys

android_path = pathlib.Path(sys.argv[1])
ios_path = pathlib.Path(sys.argv[2])
url = sys.argv[3].rstrip("/")
anon = sys.argv[4]

android_path.parent.mkdir(parents=True, exist_ok=True)
android_path.write_text(
    json.dumps({"url": url, "anonKey": anon}, indent=2) + "\n",
    encoding="utf-8",
)

ios_path.parent.mkdir(parents=True, exist_ok=True)
with ios_path.open("wb") as f:
    plistlib.dump({"url": url, "anonKey": anon}, f, sort_keys=False)

print(f"Updated {android_path}")
print(f"Updated {ios_path}")
PY

if [[ -n "${SUPABASE_SERVICE_ROLE_KEY}" && -f "${ADMIN_ENV}" ]]; then
  SUPABASE_SERVICE_ROLE_KEY="${SUPABASE_SERVICE_ROLE_KEY}" python3 - "${ADMIN_ENV}" "${SUPABASE_URL}" <<'PY'
import os
import pathlib
import sys

env_path = pathlib.Path(sys.argv[1])
url = sys.argv[2].rstrip("/")
svc = os.environ["SUPABASE_SERVICE_ROLE_KEY"]

lines = env_path.read_text(encoding="utf-8").splitlines()
out = []
saw_url = False
saw_key = False
for line in lines:
    if line.startswith("SUPABASE_URL="):
        out.append(f"SUPABASE_URL={url}")
        saw_url = True
    elif line.startswith("SUPABASE_SERVICE_ROLE_KEY="):
        out.append(f"SUPABASE_SERVICE_ROLE_KEY={svc}")
        saw_key = True
    else:
        out.append(line)
if not saw_url:
    out.append(f"SUPABASE_URL={url}")
if not saw_key:
    out.append(f"SUPABASE_SERVICE_ROLE_KEY={svc}")

env_path.write_text("\n".join(out) + "\n", encoding="utf-8")
print(f"Updated {env_path}")
PY
fi

echo "Client endpoint cutover complete."
