#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INFRA_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_EXAMPLE="${INFRA_DIR}/.env.example"
ENV_FILE="${INFRA_DIR}/.env"

FORCE=false
if [[ "${1:-}" == "--force" ]]; then
  FORCE=true
fi

if [[ -f "${ENV_FILE}" && "${FORCE}" != "true" ]]; then
  echo "Error: ${ENV_FILE} already exists. Pass --force to regenerate." >&2
  exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "Error: python3 is required to generate signed Supabase JWTs." >&2
  exit 1
fi

cp "${ENV_EXAMPLE}" "${ENV_FILE}"
chmod 600 "${ENV_FILE}"

python3 - "${ENV_FILE}" <<'PY'
import base64
import hashlib
import hmac
import json
import pathlib
import secrets
import string
import sys
import time

env_path = pathlib.Path(sys.argv[1])
alnum = string.ascii_letters + string.digits
postgres_pw = "".join(secrets.choice(alnum) for _ in range(32))
jwt_secret = secrets.token_hex(32)
dashboard_pw = "".join(secrets.choice(alnum) for _ in range(24))
rtdn_token = secrets.token_hex(24)

def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")

def sign_jwt(role: str) -> str:
    now = int(time.time())
    header = {"alg": "HS256", "typ": "JWT"}
    payload = {
        "role": role,
        "iss": "supabase",
        "iat": now,
        "exp": now + 10 * 365 * 24 * 3600,
    }
    h = b64url(json.dumps(header, separators=(",", ":")).encode("utf-8"))
    p = b64url(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    signing_input = f"{h}.{p}".encode("ascii")
    sig = hmac.new(jwt_secret.encode("utf-8"), signing_input, hashlib.sha256).digest()
    return f"{h}.{p}.{b64url(sig)}"

replacements = {
    "POSTGRES_PASSWORD=": f"POSTGRES_PASSWORD={postgres_pw}",
    "JWT_SECRET=": f"JWT_SECRET={jwt_secret}",
    "ANON_KEY=": f"ANON_KEY={sign_jwt('anon')}",
    "SERVICE_ROLE_KEY=": f"SERVICE_ROLE_KEY={sign_jwt('service_role')}",
    "DASHBOARD_PASSWORD=": f"DASHBOARD_PASSWORD={dashboard_pw}",
    "GOOGLE_PLAY_RTDN_TOKEN=": f"GOOGLE_PLAY_RTDN_TOKEN={rtdn_token}",
}

lines = env_path.read_text(encoding="utf-8").splitlines()
out = []
for line in lines:
    replaced = False
    for prefix, new_line in replacements.items():
        if line.startswith(prefix):
            out.append(new_line)
            replaced = True
            break
    if not replaced:
        out.append(line)

env_path.write_text("\n".join(out) + "\n", encoding="utf-8")
PY

echo "Generated ${ENV_FILE} (mode 600) with strong secrets and signed HS256 JWT keys."
echo "Next steps:"
echo "  1. Fill optional OAuth / Google Play / Apple secrets in ${ENV_FILE}."
echo "  2. Run: sudo bash scripts/bootstrap-vm.sh --init-schema"
