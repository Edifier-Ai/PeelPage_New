#!/usr/bin/env bash
set -euo pipefail

# Provision zero-extra-cost GCP monitoring, email alerting, $45 monthly gross budget guard
# (80% warn / 100% crit / 130% auto-stop trigger) + $60 all-projects account safety net,
# Cloud Scheduler cron, Uptime Checks, split log-based alert policies, and cleanup policies.

GCP_PROJECT_ID="${GCP_PROJECT_ID:-peelpage-penguinjournal}"
GCP_REGION="${GCP_REGION:-us-central1}"
GCP_ZONE="${GCP_ZONE:-${GCP_REGION}-a}"
VM_NAME="${VM_NAME:-peelpage-api}"
ADMIN_DOMAIN="${ADMIN_DOMAIN:-admin-peelpage.poyocraft.com}"
ADMIN_PUBLIC_URL="${ADMIN_PUBLIC_URL:-https://${ADMIN_DOMAIN}}"
ALERT_EMAIL="${ALERT_EMAIL:-421779639@qq.com}"
MONTHLY_BUDGET_USD="${MONTHLY_BUDGET_USD:-45}"
ACCOUNT_SAFETY_BUDGET_USD="${ACCOUNT_SAFETY_BUDGET_USD:-60}"
BACKUP_BUCKET="${BACKUP_BUCKET:-peelpage-db-backups-${GCP_PROJECT_ID}}"
RUN_SOURCES_BUCKET="${RUN_SOURCES_BUCKET:-run-sources-${GCP_PROJECT_ID}-${GCP_REGION}}"
AR_REPO="${AR_REPO:-cloud-run-source-deploy}"
BUDGET_TOPIC="${BUDGET_TOPIC:-peelpage-budget-alerts}"
BUDGET_SUB="${BUDGET_SUB:-peelpage-budget-alerts-push}"
BUDGET_PUSH_SA="${BUDGET_PUSH_SA:-peelpage-budget-push}"
SCHEDULER_SA="${SCHEDULER_SA:-peelpage-ops-scheduler}"
SCHEDULER_JOB="${SCHEDULER_JOB:-peelpage-ops-monitor-check}"
ADMIN_SA_NAME="${ADMIN_SA_NAME:-peelpage-admin-run}"

gcloud config set project "${GCP_PROJECT_ID}" >/dev/null
ACCESS_TOKEN="$(gcloud auth print-access-token)"
PROJECT_NUMBER="$(gcloud projects describe "${GCP_PROJECT_ID}" --format='value(projectNumber)')"
BILLING_ACCOUNT="$(gcloud billing projects describe "${GCP_PROJECT_ID}" --format='value(billingAccountName)' | sed 's|billingAccounts/||')"

echo "==> Project: ${GCP_PROJECT_ID} (#${PROJECT_NUMBER}), Billing: ${BILLING_ACCOUNT}"

echo "==> 1. Enabling required APIs (billingbudgets, cloudscheduler, monitoring, logging)"
gcloud services enable \
  billingbudgets.googleapis.com \
  cloudscheduler.googleapis.com \
  monitoring.googleapis.com \
  logging.googleapis.com \
  pubsub.googleapis.com >/dev/null

echo "==> 2. Applying cost-leak cleanup policies (Artifact Registry keep-3, GCS lifecycles)"
AR_POLICY_FILE="$(mktemp)"
cat > "${AR_POLICY_FILE}" <<'JSON'
[
  {
    "name": "delete-old-images",
    "action": { "type": "Delete" },
    "condition": { "olderThan": "259200s" }
  },
  {
    "name": "keep-latest-3",
    "action": { "type": "Keep" },
    "mostRecentVersions": { "keepCount": 3 }
  }
]
JSON
gcloud artifacts repositories set-cleanup-policies "${AR_REPO}" \
  --location="${GCP_REGION}" \
  --policy="${AR_POLICY_FILE}" \
  --no-dry-run >/dev/null 2>&1 || true
rm -f "${AR_POLICY_FILE}"

BACKUP_LC_FILE="$(mktemp)"
cat > "${BACKUP_LC_FILE}" <<'JSON'
{
  "rule": [
    {
      "action": { "type": "Delete" },
      "condition": { "age": 30, "isLive": true }
    },
    {
      "action": { "type": "Delete" },
      "condition": { "daysSinceNoncurrentTime": 7, "isLive": false }
    }
  ]
}
JSON
gcloud storage buckets update "gs://${BACKUP_BUCKET}" --lifecycle-file="${BACKUP_LC_FILE}" >/dev/null 2>&1 || true
rm -f "${BACKUP_LC_FILE}"

if gcloud storage buckets describe "gs://${RUN_SOURCES_BUCKET}" >/dev/null 2>&1; then
  SRC_LC_FILE="$(mktemp)"
  cat > "${SRC_LC_FILE}" <<'JSON'
{
  "rule": [
    {
      "action": { "type": "Delete" },
      "condition": { "age": 7 }
    }
  ]
}
JSON
  gcloud storage buckets update "gs://${RUN_SOURCES_BUCKET}" --lifecycle-file="${SRC_LC_FILE}" >/dev/null 2>&1 || true
  rm -f "${SRC_LC_FILE}"
fi

echo "==> 3. Ensuring Cloud Monitoring Email Notification Channel (${ALERT_EMAIL})"
CHANNEL_NAME="$(
  ACCESS_TOKEN="${ACCESS_TOKEN}" GCP_PROJECT_ID="${GCP_PROJECT_ID}" ALERT_EMAIL="${ALERT_EMAIL}" python3 - <<'PY'
import json, os, urllib.request

token = os.environ["ACCESS_TOKEN"]
project = os.environ["GCP_PROJECT_ID"]
email = os.environ["ALERT_EMAIL"]
base = f"https://monitoring.googleapis.com/v3/projects/{project}/notificationChannels"
headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}

req = urllib.request.Request(base, headers=headers)
with urllib.request.urlopen(req, timeout=15) as resp:
    channels = json.loads(resp.read().decode()).get("notificationChannels", [])

for ch in channels:
    if ch.get("type") == "email" and (ch.get("labels") or {}).get("email_address") == email:
        print(ch["name"])
        raise SystemExit(0)

body = json.dumps({
    "type": "email",
    "displayName": f"PeelPage Ops Alert ({email})",
    "labels": {"email_address": email},
    "enabled": True,
}).encode("utf-8")
req = urllib.request.Request(base, data=body, headers=headers, method="POST")
with urllib.request.urlopen(req, timeout=15) as resp:
    created = json.loads(resp.read().decode())
print(created["name"])
PY
)"
echo "    Channel: ${CHANNEL_NAME}"

echo "==> 4. Ensuring Budget Pub/Sub topic, push SA & push subscription"
if ! gcloud pubsub topics describe "${BUDGET_TOPIC}" >/dev/null 2>&1; then
  gcloud pubsub topics create "${BUDGET_TOPIC}" >/dev/null
fi
gcloud pubsub topics add-iam-policy-binding "${BUDGET_TOPIC}" \
  --member="serviceAccount:billing-budget-alert@system.gserviceaccount.com" \
  --role="roles/pubsub.publisher" >/dev/null 2>&1 || true

BUDGET_PUSH_SA_EMAIL="${BUDGET_PUSH_SA}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${BUDGET_PUSH_SA_EMAIL}" >/dev/null 2>&1; then
  gcloud iam service-accounts create "${BUDGET_PUSH_SA}" \
    --display-name="PeelPage Budget Pub/Sub Push OIDC" >/dev/null
fi

BUDGET_WEBHOOK_URL="${ADMIN_PUBLIC_URL}/api/monitor/budget-webhook"
if ! gcloud pubsub subscriptions describe "${BUDGET_SUB}" >/dev/null 2>&1; then
  gcloud pubsub subscriptions create "${BUDGET_SUB}" \
    --topic="${BUDGET_TOPIC}" \
    --push-endpoint="${BUDGET_WEBHOOK_URL}" \
    --push-auth-service-account="${BUDGET_PUSH_SA_EMAIL}" \
    --push-auth-token-audience="${BUDGET_WEBHOOK_URL}" \
    --ack-deadline=30 \
    --min-retry-delay=10s \
    --max-retry-delay=600s >/dev/null
else
  gcloud pubsub subscriptions modify-push-config "${BUDGET_SUB}" \
    --push-endpoint="${BUDGET_WEBHOOK_URL}" \
    --push-auth-service-account="${BUDGET_PUSH_SA_EMAIL}" \
    --push-auth-token-audience="${BUDGET_WEBHOOK_URL}" >/dev/null
fi

echo "==> 5. Ensuring GCP Cloud Billing Budgets (\$${MONTHLY_BUDGET_USD} project gross + \$${ACCOUNT_SAFETY_BUDGET_USD} account safety net)"
if [[ -n "${BILLING_ACCOUNT}" ]]; then
  BILLING_CURRENCY="$(gcloud billing accounts describe "${BILLING_ACCOUNT}" --format='value(currencyCode)' 2>/dev/null || echo 'USD')"
  BILLING_CURRENCY="${BILLING_CURRENCY:-USD}"
  ACCESS_TOKEN="${ACCESS_TOKEN}" BILLING_ACCOUNT="${BILLING_ACCOUNT}" BILLING_CURRENCY="${BILLING_CURRENCY}" \
  GCP_PROJECT_ID="${GCP_PROJECT_ID}" PROJECT_NUMBER="${PROJECT_NUMBER}" \
  MONTHLY_BUDGET_USD="${MONTHLY_BUDGET_USD}" ACCOUNT_SAFETY_BUDGET_USD="${ACCOUNT_SAFETY_BUDGET_USD}" \
  CHANNEL_NAME="${CHANNEL_NAME}" BUDGET_TOPIC="projects/${GCP_PROJECT_ID}/topics/${BUDGET_TOPIC}" \
  python3 - <<'PY'
import json, math, os, urllib.request, urllib.error

token = os.environ["ACCESS_TOKEN"]
ba = os.environ["BILLING_ACCOUNT"]
currency = (os.environ.get("BILLING_CURRENCY") or "USD").strip().upper()
project_id = os.environ["GCP_PROJECT_ID"]
project_num = os.environ["PROJECT_NUMBER"]
budget_usd = float(os.environ["MONTHLY_BUDGET_USD"])
account_budget_usd = float(os.environ["ACCOUNT_SAFETY_BUDGET_USD"])
usd_to_currency = {
    "USD": 1.0,
    "SGD": 1.34,
    "CNY": 7.25,
    "HKD": 7.80,
    "EUR": 0.93,
    "GBP": 0.79,
    "JPY": 152.0,
}
rate = usd_to_currency.get(currency, 1.0)
project_units = str(int(math.ceil(budget_usd * rate)))
account_units = str(int(math.ceil(account_budget_usd * rate)))
channel = os.environ["CHANNEL_NAME"]
topic = os.environ["BUDGET_TOPIC"]

headers = {
    "Authorization": f"Bearer {token}",
    "Content-Type": "application/json",
    "x-goog-user-project": project_id,
}
base = f"https://billingbudgets.googleapis.com/v1/billingAccounts/{ba}/budgets"

# Use EXCLUDE_ALL_CREDITS so Free Trial / promo credits never mask abnormal spending spikes.
specs = [
    (
        "PeelPage Monthly Budget",
        {
            "displayName": f"PeelPage Monthly Budget ({project_units} {currency} / ~${int(budget_usd)} USD Gross)",
            "budgetFilter": {
                "projects": [f"projects/{project_num}"],
                "calendarPeriod": "MONTH",
                "creditTypesTreatment": "EXCLUDE_ALL_CREDITS",
            },
            "amount": {
                "specifiedAmount": {
                    "currencyCode": currency,
                    "units": project_units,
                }
            },
            "thresholdRules": [
                {"thresholdPercent": 0.8, "spendBasis": "CURRENT_SPEND"},
                {"thresholdPercent": 1.0, "spendBasis": "CURRENT_SPEND"},
                {"thresholdPercent": 1.0, "spendBasis": "FORECASTED_SPEND"},
                {"thresholdPercent": 1.3, "spendBasis": "CURRENT_SPEND"},
            ],
            "notificationsRule": {
                "pubsubTopic": topic,
                "schemaVersion": "1.0",
                "monitoringNotificationChannels": [channel],
                "disableDefaultIamRecipients": False,
            },
        },
    ),
    (
        "GCP Account Total Safety Budget",
        {
            "displayName": f"GCP Account Total Safety Budget ({account_units} {currency} / ~${int(account_budget_usd)} USD Gross)",
            "budgetFilter": {
                "calendarPeriod": "MONTH",
                "creditTypesTreatment": "EXCLUDE_ALL_CREDITS",
            },
            "amount": {
                "specifiedAmount": {
                    "currencyCode": currency,
                    "units": account_units,
                }
            },
            "thresholdRules": [
                {"thresholdPercent": 0.5, "spendBasis": "CURRENT_SPEND"},
                {"thresholdPercent": 0.8, "spendBasis": "CURRENT_SPEND"},
                {"thresholdPercent": 1.0, "spendBasis": "CURRENT_SPEND"},
            ],
            "notificationsRule": {
                "monitoringNotificationChannels": [channel],
                "disableDefaultIamRecipients": False,
            },
        },
    ),
]

try:
    req = urllib.request.Request(base, headers=headers)
    with urllib.request.urlopen(req, timeout=20) as resp:
        existing = json.loads(resp.read().decode()).get("budgets", [])
    for prefix, spec in specs:
        match = next((b for b in existing if b.get("displayName", "").startswith(prefix)), None)
        if match:
            url = f"https://billingbudgets.googleapis.com/v1/{match['name']}?updateMask=displayName,budgetFilter,amount,thresholdRules,notificationsRule"
            req = urllib.request.Request(url, data=json.dumps(spec).encode("utf-8"), headers=headers, method="PATCH")
            with urllib.request.urlopen(req, timeout=20) as resp:
                res = json.loads(resp.read().decode())
            print(f"    Updated budget: {spec['displayName']} -> {res.get('name')}")
        else:
            req = urllib.request.Request(base, data=json.dumps(spec).encode("utf-8"), headers=headers, method="POST")
            with urllib.request.urlopen(req, timeout=20) as resp:
                res = json.loads(resp.read().decode())
            print(f"    Created budget: {spec['displayName']} -> {res.get('name')}")
except urllib.error.HTTPError as e:
    print(f"    Budget API HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:600]}")
    raise
PY
fi

echo "==> 6. Ensuring Log-Based Alert Policy & Free Uptime Checks -> ${ALERT_EMAIL}"
ACCESS_TOKEN="${ACCESS_TOKEN}" GCP_PROJECT_ID="${GCP_PROJECT_ID}" CHANNEL_NAME="${CHANNEL_NAME}" \
ADMIN_PUBLIC_URL="${ADMIN_PUBLIC_URL}" VM_NAME="${VM_NAME}" python3 - <<'PY'
import json, os, urllib.request, urllib.error

token = os.environ["ACCESS_TOKEN"]
project = os.environ["GCP_PROJECT_ID"]
channel = os.environ["CHANNEL_NAME"]
admin_url = os.environ["ADMIN_PUBLIC_URL"].rstrip("/")
monitor_url = f"{admin_url}/monitor"
ops_url = f"{admin_url}/ops"
vm_name = os.environ["VM_NAME"]
gcp_vm_url = f"https://console.cloud.google.com/compute/instances?project={project}"
headers = {"Authorization": f"Bearer {token}", "Content-Type": "application/json"}

def req_json(url, method="GET", body=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=20) as resp:
        raw = resp.read().decode("utf-8")
        return json.loads(raw) if raw else {}

# A. Log-based alert policy for PeelPage Admin structured ops alerts
policies_url = f"https://monitoring.googleapis.com/v3/projects/{project}/alertPolicies"
existing_policies = req_json(policies_url).get("alertPolicies", [])

def _normalize_conditions(conditions):
    normalized = []
    for cond in conditions or []:
        item = {"displayName": cond.get("displayName")}
        if "conditionThreshold" in cond:
            ct = cond["conditionThreshold"]
            item["conditionThreshold"] = {
                "filter": ct.get("filter"),
                "comparison": ct.get("comparison"),
                "thresholdValue": float(ct.get("thresholdValue", 0)),
                "duration": ct.get("duration"),
                "aggregations": ct.get("aggregations") or [],
                "trigger": ct.get("trigger") or {},
            }
        if "conditionMatchedLog" in cond:
            cm = cond["conditionMatchedLog"]
            item["conditionMatchedLog"] = {
                "filter": cm.get("filter"),
                "labelExtractors": cm.get("labelExtractors") or {},
            }
        normalized.append(item)
    return normalized

def _policy_matches(existing, spec):
    if existing.get("combiner") != spec.get("combiner"):
        return False
    if bool(existing.get("enabled", True)) != bool(spec.get("enabled", True)):
        return False
    if (existing.get("notificationChannels") or []) != (spec.get("notificationChannels") or []):
        return False
    if (existing.get("documentation") or {}) != (spec.get("documentation") or {}):
        return False
    if "alertStrategy" in spec and (existing.get("alertStrategy") or {}) != spec["alertStrategy"]:
        return False
    return _normalize_conditions(existing.get("conditions")) == _normalize_conditions(spec.get("conditions"))

def ensure_policy(display_name, spec):
    match = next((p for p in existing_policies if p.get("displayName") == display_name), None)
    if match:
        if _policy_matches(match, spec):
            print(f"    Policy up-to-date: {display_name}")
            return match["name"]
        update_fields = [k for k in spec.keys() if k != "name"]
        patch_body = dict(spec)
        patch_body["name"] = match["name"]
        patch_url = f"https://monitoring.googleapis.com/v3/{match['name']}?updateMask={','.join(update_fields)}"
        updated = req_json(patch_url, method="PATCH", body=patch_body)
        print(f"    Updated policy: {display_name}")
        return updated["name"]
    created = req_json(policies_url, method="POST", body=spec)
    print(f"    Created policy: {display_name}")
    return created["name"]

# Split log-based alert policies by bucket so critical outages and budget circuit actions are never throttled by routine warnings.
log_alert_doc = {
    "subject": "${log.extracted_label.alert_title}",
    "content": (
        "### 发生了什么\n"
        "${log.extracted_label.alert_what}\n\n"
        "### 你现在该怎么做\n"
        "${log.extracted_label.alert_steps}\n\n"
        "### 打开哪个页面、操作什么\n"
        "${log.extracted_label.alert_where}\n\n"
        "---\n"
        f"运维监控看板：{monitor_url}"
    ),
    "mimeType": "text/markdown",
}
log_extractors = {
    "alert_title": "EXTRACT(jsonPayload.subject)",
    "alert_what": "EXTRACT(jsonPayload.what_happened)",
    "alert_steps": "EXTRACT(jsonPayload.what_to_do)",
    "alert_where": "EXTRACT(jsonPayload.where_to_act)",
    "alert_detail": "EXTRACT(jsonPayload.message)",
}

for policy_name, cond_name, bucket, rate_period in [
    ("PeelPage Ops Alert - Budget & Circuit", "PeelPage 预算与停机熔断告警", "budget", "300s"),
    ("PeelPage Ops Alert - Critical Outage", "PeelPage 严重故障告警", "critical", "300s"),
    ("PeelPage Ops Alert - Warning & Recovery", "PeelPage 预警与恢复通知", "warning", "300s"),
]:
    ensure_policy(
        policy_name,
        {
            "displayName": policy_name,
            "documentation": log_alert_doc,
            "combiner": "OR",
            "conditions": [
                {
                    "displayName": cond_name,
                    "conditionMatchedLog": {
                        "filter": f'jsonPayload.peelpage_ops_alert=true AND jsonPayload.alert_bucket="{bucket}"',
                        "labelExtractors": log_extractors,
                    },
                }
            ],
            "alertStrategy": {
                "notificationRateLimit": {"period": rate_period},
                "autoClose": "1800s",
            },
            "notificationChannels": [channel],
            "enabled": True,
        },
    )

# Retire legacy merged single policy if present to prevent duplicate emails.
legacy_policy = next((p for p in existing_policies if p.get("displayName") == "PeelPage Ops Structured Alert Email"), None)
if legacy_policy:
    req_json(f"https://monitoring.googleapis.com/v3/{legacy_policy['name']}", method="DELETE")
    print(f"    Removed legacy merged policy: {legacy_policy['displayName']}")

# B. Free Uptime Checks for API health, Edge Functions, and app-ads.txt
uptime_url = f"https://monitoring.googleapis.com/v3/projects/{project}/uptimeCheckConfigs"
existing_uptimes = req_json(uptime_url).get("uptimeCheckConfigs", [])

uptime_targets = [
    {
        "name": "PeelPage API Health",
        "host": "api-peelpage.poyocraft.com",
        "path": "/health",
        "condition_name": "PeelPage API 网关 (/health) 连续检测失败",
        "subject": "【PeelPage 严重告警】API 网关 (/health) 连续访问失败",
        "doc": (
            "### 发生了什么\n"
            "后端主入口 `https://api-peelpage.poyocraft.com/health` 在全球 6 个探测节点中已有 2 个及以上连续 5 分钟无法访问。"
            "此时 App 无法登录和同步手账数据，商城内购验单也会中断。\n\n"
            "### 你现在该怎么做\n"
            f"1. 先打开运维监控看板，查看 `{vm_name}` 主机状态是否为「运行中」，以及是否触发了预算自动停机。\n"
            "2. 若主机状态为「已停机」且费用核实无异常，直接恢复开机；若主机仍在运行，登录 GCP 控制台检查 Caddy 网关容器日志或重启主机。\n"
            "3. 操作后等待约 1 分钟，点击看板右上角「立即刷新巡检」，确认 `/health` 恢复为绿色 `HTTP 200`。\n\n"
            "### 打开哪个页面、操作什么\n"
            f"- 运维监控看板（优先打开）：{monitor_url}\n"
            f"  - 查看顶部「后端主机（{vm_name}）」与「主机资源与容器状态」\n"
            "  - 若主机已停机：在「费用预算与自动停机熔断」卡片下方填备注，点击「解除熔断并恢复开机」或「启动主机」\n"
            f"- 远程运维开关（如需先向用户展示维护提示）：{ops_url} → 勾选「开启服务维护提示」→ 点击「保存运维开关」\n"
            f"- GCP 虚拟机控制台（排查容器或强制重启主机）：{gcp_vm_url}\n"
            f"  - 点击实例 `{vm_name}` → 顶部可点「启动」/「重置」，或点「SSH」执行 `cd /opt/peelpage/infra/gcp-supabase && sudo docker compose ps`"
        ),
    },
    {
        "name": "PeelPage Edge Functions Health",
        "host": "api-peelpage.poyocraft.com",
        "path": "/functions/v1/_health",
        "condition_name": "PeelPage 服务端函数 (_health) 连续检测失败",
        "subject": "【PeelPage 严重告警】服务端函数 (_health) 连续访问失败",
        "doc": (
            "### 发生了什么\n"
            "服务端函数健康入口 `https://api-peelpage.poyocraft.com/functions/v1/_health` 在全球至少 2 个探测节点连续 5 分钟访问失败。"
            "此时会员收据验单、手账奖励发放、账号注销和 Google Play 订阅同步等后端函数不可用。\n\n"
            "### 你现在该怎么做\n"
            "1. 打开运维监控看板，先看「线上端点探活与证书寿命」中 `/health` 是否仍为绿色 `HTTP 200`（用于区分单个容器故障或整机离线）。\n"
            "2. 查看「主机资源与容器状态」里的 `kong`、`functions`、`db` 标签是否标红或频繁重启。\n"
            "3. 若整机离线先启动主机；若仅 `functions` 或 `kong` 容器异常，通过 GCP SSH 重启对应容器并查看报错日志。\n\n"
            "### 打开哪个页面、操作什么\n"
            f"- 运维监控看板（优先打开）：{monitor_url}\n"
            "  - 查看「主机资源与容器状态」中的 `kong`、`functions`、`db` 状态，以及「线上端点探活与证书寿命」中的 `Edge Functions (_health)` 行\n"
            "  - 处理后点右上角「立即刷新巡检」确认恢复 `HTTP 200`\n"
            f"- GCP 虚拟机控制台（重启异常容器）：{gcp_vm_url}\n"
            f"  - 点击 `{vm_name}` → 点击「SSH」执行 `cd /opt/peelpage/infra/gcp-supabase && sudo docker compose restart functions kong` 并查看 `sudo docker compose logs --tail=80 functions`"
        ),
    },
    {
        "name": "PoyoCraft app-ads.txt",
        "host": "poyocraft.com",
        "path": "/app-ads.txt",
        "condition_name": "PoyoCraft 官网 app-ads.txt 连续检测失败",
        "subject": "【PeelPage 严重告警】官网广告验权文件 (app-ads.txt) 连续访问失败",
        "doc": (
            "### 发生了什么\n"
            "官网广告验权文件 `https://poyocraft.com/app-ads.txt` 在全球至少 2 个探测节点连续 5 分钟无法访问。"
            "该文件由 Cloudflare Workers 托管，持续不可达会影响广告平台验权与广告填充收益。\n\n"
            "### 你现在该怎么做\n"
            "1. 在浏览器直接访问 `https://poyocraft.com/app-ads.txt` 确认是否能正常打开文本内容。\n"
            "2. 打开运维监控看板核对 `app-ads.txt` 与 `poyocraft.com` 探活状态。\n"
            "3. 登录 Cloudflare 控制台检查 Worker `poyocraft-site` 部署记录、自定义域名绑定与 DNS 解析。\n\n"
            "### 打开哪个页面、操作什么\n"
            f"- 运维监控看板：{monitor_url}\n"
            "  - 查看「线上端点探活与证书寿命」中的 `广告验权文件 (app-ads.txt)` 与 `合规官网 (poyocraft.com)`，点右上角「立即刷新巡检」复测\n"
            "- Cloudflare 控制台：https://dash.cloudflare.com/\n"
            "  - 进入「Workers & Pages」→ 点击 `poyocraft-site` → 检查「Deployments」和「Settings → Domains & Routes」中 `poyocraft.com` 路由状态\n"
            "  - 进入域名 `poyocraft.com` →「DNS」核对解析与 SSL 状态"
        ),
    },
]

for target in uptime_targets:
    name = target["name"]
    host = target["host"]
    path = target["path"]
    match = next((u for u in existing_uptimes if u.get("displayName") == name), None)
    if match:
        check_id = match["name"].split("/")[-1]
        print(f"    Uptime check exists: {name} ({check_id})")
    else:
        created = req_json(
            uptime_url,
            method="POST",
            body={
                "displayName": name,
                "monitoredResource": {
                    "type": "uptime_url",
                    "labels": {"project_id": project, "host": host},
                },
                "httpCheck": {
                    "path": path,
                    "port": 443,
                    "useSsl": True,
                    "validateSsl": True,
                    "requestMethod": "GET",
                },
                "period": "300s",
                "timeout": "10s",
            },
        )
        check_id = created["name"].split("/")[-1]
        print(f"    Created uptime check: {name} ({check_id})")

    ensure_policy(
        f"PeelPage Down Alert: {name}",
        {
            "displayName": f"PeelPage Down Alert: {name}",
            "documentation": {
                "subject": target["subject"],
                "content": target["doc"],
                "mimeType": "text/markdown",
            },
            "combiner": "OR",
            "conditions": [
                {
                    "displayName": target["condition_name"],
                    "conditionThreshold": {
                        "filter": f'metric.type="monitoring.googleapis.com/uptime_check/check_passed" AND resource.type="uptime_url" AND metric.label.check_id="{check_id}"',
                        # REDUCE_COUNT_FALSE counts failed probe regions; > 1 fires when at least 2 of 6 regions fail.
                        "comparison": "COMPARISON_GT",
                        "thresholdValue": 1,
                        "duration": "300s",
                        "aggregations": [
                            {
                                "alignmentPeriod": "300s",
                                "perSeriesAligner": "ALIGN_NEXT_OLDER",
                                "crossSeriesReducer": "REDUCE_COUNT_FALSE",
                            }
                        ],
                        "trigger": {"count": 1},
                    },
                }
            ],
            "notificationChannels": [channel],
            "enabled": True,
        },
    )
PY

echo "==> 7. Ensuring Cloud Scheduler SA & 10-minute cron job (${SCHEDULER_JOB})"
SCHEDULER_SA_EMAIL="${SCHEDULER_SA}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${SCHEDULER_SA_EMAIL}" >/dev/null 2>&1; then
  gcloud iam service-accounts create "${SCHEDULER_SA}" \
    --display-name="PeelPage Ops Monitor Scheduler" >/dev/null
fi

CHECK_URL="${ADMIN_PUBLIC_URL}/api/monitor/check"
if ! gcloud scheduler jobs describe "${SCHEDULER_JOB}" --location="${GCP_REGION}" >/dev/null 2>&1; then
  gcloud scheduler jobs create http "${SCHEDULER_JOB}" \
    --location="${GCP_REGION}" \
    --schedule="*/10 * * * *" \
    --time-zone="Asia/Shanghai" \
    --uri="${CHECK_URL}" \
    --http-method=POST \
    --headers="Content-Type=application/json" \
    --message-body='{"notify":true}' \
    --oidc-service-account-email="${SCHEDULER_SA_EMAIL}" \
    --oidc-token-audience="${CHECK_URL}" \
    --attempt-deadline=60s >/dev/null
else
  gcloud scheduler jobs update http "${SCHEDULER_JOB}" \
    --location="${GCP_REGION}" \
    --schedule="*/10 * * * *" \
    --time-zone="Asia/Shanghai" \
    --uri="${CHECK_URL}" \
    --http-method=POST \
    --update-headers="Content-Type=application/json" \
    --message-body='{"notify":true}' \
    --oidc-service-account-email="${SCHEDULER_SA_EMAIL}" \
    --oidc-token-audience="${CHECK_URL}" \
    --attempt-deadline=60s >/dev/null
fi

echo "==> 8. Granting least-privilege monitoring & VM auto-stop IAM roles to Cloud Run SA"
ADMIN_SA_EMAIL="${ADMIN_SA_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
if ! gcloud iam service-accounts describe "${ADMIN_SA_EMAIL}" >/dev/null 2>&1; then
  gcloud iam service-accounts create "${ADMIN_SA_NAME}" \
    --display-name="PeelPage Admin Cloud Run Runtime" >/dev/null
fi

for role in \
  roles/monitoring.viewer \
  roles/artifactregistry.reader \
  roles/secretmanager.viewer \
  roles/bigquery.jobUser; do
  gcloud projects add-iam-policy-binding "${GCP_PROJECT_ID}" \
    --member="serviceAccount:${ADMIN_SA_EMAIL}" \
    --role="${role}" >/dev/null
done

gcloud storage buckets add-iam-policy-binding "gs://${BACKUP_BUCKET}" \
  --member="serviceAccount:${ADMIN_SA_EMAIL}" \
  --role="roles/storage.objectViewer" >/dev/null 2>&1 || true

gcloud compute instances add-iam-policy-binding "${VM_NAME}" \
  --zone="${GCP_ZONE}" \
  --member="serviceAccount:${ADMIN_SA_EMAIL}" \
  --role="roles/compute.instanceAdmin.v1" >/dev/null 2>&1 || true

echo ""
echo "==================================================================="
echo "PeelPage Ops Monitoring & \$${MONTHLY_BUDGET_USD} Budget Guard Setup Complete"
echo "==================================================================="
echo "Alert Email      : ${ALERT_EMAIL}"
echo "Notification Ch  : ${CHANNEL_NAME}"
echo "Budget Pub/Sub   : projects/${GCP_PROJECT_ID}/topics/${BUDGET_TOPIC} -> ${BUDGET_WEBHOOK_URL}"
echo "Scheduler Cron   : ${SCHEDULER_JOB} (every 10 min) -> ${CHECK_URL}"
echo "Admin Runtime SA : ${ADMIN_SA_EMAIL}"
echo "==================================================================="
