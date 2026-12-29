#!/usr/bin/env bash
set -euo pipefail
export PATH="/snap/bin:/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin:${PATH:-}"

# Lightweight 5-minute host & Docker heartbeat reporter (0 MB resident overhead).
# Writes disk, memory, swap, load, container states, and optional Apple JWT expiry
# directly into PostgreSQL public.ops_host_heartbeats via service_record_host_heartbeat().

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="${INFRA_DIR:-$(cd "${SCRIPT_DIR}/.." && pwd)}"
ENV_FILE="${INFRA_DIR}/.env"

if [[ ! -d "${INFRA_DIR}" ]]; then
  echo "Error: INFRA_DIR ${INFRA_DIR} not found." >&2
  exit 1
fi

PAYLOAD_JSON="$(
  ENV_FILE="${ENV_FILE}" python3 - <<'PY'
import base64
import json
import os
import socket
import subprocess
import time

def read_env_var(path: str, key: str) -> str:
    if not os.path.isfile(path):
        return ""
    val = ""
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            if line.startswith(key + "="):
                val = line.split("=", 1)[1].strip().strip('"').strip("'")
    return val

st = os.statvfs("/")
disk_total = st.f_blocks * st.f_frsize
disk_avail = st.f_bavail * st.f_frsize
disk_used = max(0, disk_total - (st.f_bfree * st.f_frsize))
disk_pct = round((disk_used / disk_total) * 100, 2) if disk_total > 0 else 0.0

meminfo = {}
with open("/proc/meminfo", "r", encoding="utf-8") as fh:
    for line in fh:
        parts = line.split()
        if len(parts) >= 2:
            meminfo[parts[0].rstrip(":")] = int(parts[1])

mem_total_mb = meminfo.get("MemTotal", 0) // 1024
mem_avail_mb = meminfo.get("MemAvailable", meminfo.get("MemFree", 0)) // 1024
mem_used_pct = round(((mem_total_mb - mem_avail_mb) / mem_total_mb) * 100, 2) if mem_total_mb > 0 else 0.0
swap_total_mb = meminfo.get("SwapTotal", 0) // 1024
swap_free_mb = meminfo.get("SwapFree", 0) // 1024
swap_used_mb = max(0, swap_total_mb - swap_free_mb)

with open("/proc/loadavg", "r", encoding="utf-8") as fh:
    loads = fh.read().split()
load_1m = float(loads[0]) if len(loads) > 0 else 0.0
load_5m = float(loads[1]) if len(loads) > 1 else 0.0

with open("/proc/uptime", "r", encoding="utf-8") as fh:
    uptime_sec = int(float(fh.read().split()[0]))

containers = []
try:
    ps = subprocess.run(
        ["docker", "ps", "-a", "--filter", "name=peelpage-supabase-", "--format", "{{.Names}}"],
        capture_output=True, text=True, timeout=10, check=False
    )
    names = [n.strip() for n in ps.stdout.splitlines() if n.strip()]
    if names:
        insp = subprocess.run(["docker", "inspect", *names], capture_output=True, text=True, timeout=10, check=False)
        if insp.returncode == 0:
            for item in json.loads(insp.stdout):
                raw_name = str(item.get("Name", "")).lstrip("/")
                short_name = raw_name.replace("peelpage-supabase-", "").rsplit("-", 1)[0]
                state = item.get("State") or {}
                health = (state.get("Health") or {}).get("Status") or "none"
                containers.append({
                    "name": short_name or raw_name,
                    "state": str(state.get("Status") or "unknown"),
                    "health": str(health),
                    "restarts": int(item.get("RestartCount") or 0),
                })
except Exception:
    pass

env_file = os.environ.get("ENV_FILE", "")
storage_backend = read_env_var(env_file, "STORAGE_BACKEND") or "file"
apple_jwt_days_left = None
apple_token = read_env_var(env_file, "APPLE_APP_STORE_SERVER_API_BEARER")
if apple_token and apple_token.count(".") == 2:
    try:
        payload_b64 = apple_token.split(".")[1]
        payload_b64 += "=" * ((4 - len(payload_b64) % 4) % 4)
        claims = json.loads(base64.urlsafe_b64decode(payload_b64).decode("utf-8"))
        exp = claims.get("exp")
        if isinstance(exp, (int, float)):
            apple_jwt_days_left = int((exp - time.time()) // 86400)
    except Exception:
        apple_jwt_days_left = None

print(json.dumps({
    "host_name": socket.gethostname(),
    "disk_total_bytes": disk_total,
    "disk_used_bytes": disk_used,
    "disk_used_percent": disk_pct,
    "mem_total_mb": mem_total_mb,
    "mem_available_mb": mem_avail_mb,
    "mem_used_percent": mem_used_pct,
    "swap_total_mb": swap_total_mb,
    "swap_used_mb": swap_used_mb,
    "load_1m": load_1m,
    "load_5m": load_5m,
    "uptime_seconds": uptime_sec,
    "containers": containers,
    "apple_jwt_days_left": apple_jwt_days_left,
    "storage_backend": storage_backend,
}, ensure_ascii=False))
PY
)"

cd "${INFRA_DIR}"
docker compose exec -T -e HB_PAYLOAD="${PAYLOAD_JSON}" db sh -lc '
psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -v payload="$HB_PAYLOAD" <<SQL >/dev/null
select public.service_record_host_heartbeat(
    (:'\''payload'\''::jsonb->>'\''host_name'\''),
    (:'\''payload'\''::jsonb->>'\''disk_total_bytes'\'')::bigint,
    (:'\''payload'\''::jsonb->>'\''disk_used_bytes'\'')::bigint,
    (:'\''payload'\''::jsonb->>'\''disk_used_percent'\'')::numeric,
    (:'\''payload'\''::jsonb->>'\''mem_total_mb'\'')::integer,
    (:'\''payload'\''::jsonb->>'\''mem_available_mb'\'')::integer,
    (:'\''payload'\''::jsonb->>'\''mem_used_percent'\'')::numeric,
    (:'\''payload'\''::jsonb->>'\''swap_total_mb'\'')::integer,
    (:'\''payload'\''::jsonb->>'\''swap_used_mb'\'')::integer,
    (:'\''payload'\''::jsonb->>'\''load_1m'\'')::numeric,
    (:'\''payload'\''::jsonb->>'\''load_5m'\'')::numeric,
    (:'\''payload'\''::jsonb->>'\''uptime_seconds'\'')::bigint,
    coalesce(:'\''payload'\''::jsonb->'\''containers'\'', '\''[]'\''::jsonb),
    nullif(:'\''payload'\''::jsonb->>'\''apple_jwt_days_left'\'', '\'''\'')::integer,
    (:'\''payload'\''::jsonb->>'\''storage_backend'\'')
);
SQL
'
