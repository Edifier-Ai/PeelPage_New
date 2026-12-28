import crypto from "crypto";

export type NotificationPayload = {
  alertKey: string;
  severity: "ok" | "warn" | "crit" | "action";
  title: string;
  message: string;
  whatHappened?: string;
  whatToDo?: string;
  whereToAct?: string;
  alertEmail: string;
  dashboardUrl?: string;
  metadata?: Record<string, unknown>;
};

export type NotificationDeliveryResult = {
  delivered: boolean;
  channels: string[];
  errors: string[];
};

const SEVERITY_PREFIX: Record<NotificationPayload["severity"], string> = {
  ok: "【PeelPage 已恢复】",
  warn: "【PeelPage 预警】",
  crit: "【PeelPage 严重告警】",
  action: "【PeelPage 自动保护】",
};

// GCP Cloud Monitoring conditionMatchedLog.labelExtractors truncates extracted labels at 1024 UTF-8 bytes.
const MAX_GCP_EXTRACTED_LABEL_BYTES = 960;

export function clampUtf8Bytes(value: string, maxBytes: number): string {
  const trimmed = value.trim();
  if (Buffer.byteLength(trimmed, "utf8") <= maxBytes) {
    return trimmed;
  }
  const suffix = "…";
  const limit = Math.max(0, maxBytes - Buffer.byteLength(suffix, "utf8"));
  let out = "";
  let used = 0;
  for (const ch of trimmed) {
    const size = Buffer.byteLength(ch, "utf8");
    if (used + size > limit) break;
    out += ch;
    used += size;
  }
  return out + suffix;
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

export async function dispatchOpsNotification(
  payload: NotificationPayload,
  env: Record<string, string | undefined> = process.env
): Promise<NotificationDeliveryResult> {
  const channels: string[] = [];
  const errors: string[] = [];
  const subject = clampUtf8Bytes(`${SEVERITY_PREFIX[payload.severity]}${payload.title}`, 240);
  const dashboardUrl =
    payload.dashboardUrl ||
    (env.ADMIN_PUBLIC_URL || "https://admin-peelpage.poyocraft.com").replace(/\/$/, "") + "/monitor";

  const whatHappened = clampUtf8Bytes(
    payload.whatHappened || payload.message,
    MAX_GCP_EXTRACTED_LABEL_BYTES
  );
  const whatToDo = clampUtf8Bytes(
    payload.whatToDo || "1. 打开运维监控看板核对异常指标。 2. 确认影响范围后按提示处理。",
    MAX_GCP_EXTRACTED_LABEL_BYTES
  );
  const whereToAct = clampUtf8Bytes(
    payload.whereToAct || `打开「运维监控」页面（${dashboardUrl}）→ 查看「全量巡检明细」与「近期告警与熔断记录」。`,
    MAX_GCP_EXTRACTED_LABEL_BYTES
  );
  const formattedTextBody = [
    `【发生了什么】\n${whatHappened}`,
    `【你现在该怎么做】\n${whatToDo}`,
    `【打开哪个页面、操作什么】\n${whereToAct}`,
    `运维监控看板：${dashboardUrl}`,
  ].join("\n\n");

  // Channel 1: Structured Cloud Logging alert payload (GCP Log-Based Alert Policies route by alert_bucket so critical/budget alerts are never throttled by routine warnings).
  const alertBucket =
    payload.alertKey.startsWith("budget")
      ? "budget"
      : payload.severity === "crit" || payload.severity === "action"
        ? "critical"
        : "warning";
  const isCloudRun = Boolean((env.K_SERVICE || "").trim());
  const enableStructuredLog = isCloudRun || (env.OPS_FORCE_GCP_LOG_ALERT || "").trim() === "true";
  if (enableStructuredLog) {
    console.error(
      JSON.stringify({
        severity: "ERROR",
        peelpage_ops_alert: true,
        alert_bucket: alertBucket,
        alert_key: payload.alertKey,
        alert_severity: payload.severity,
        alert_email: payload.alertEmail,
        subject,
        title: payload.title,
        message: clampUtf8Bytes(payload.message, MAX_GCP_EXTRACTED_LABEL_BYTES),
        what_happened: whatHappened,
        what_to_do: whatToDo,
        where_to_act: whereToAct,
        dashboard_url: dashboardUrl,
        metadata: payload.metadata ?? {},
        timestamp: new Date().toISOString(),
      })
    );
    channels.push("gcp_log_email");
  }

  // Channel 2: Optional Resend transactional email API for custom formatted HTML delivery.
  const resendKey = (env.RESEND_API_KEY || "").trim();
  const resendFrom = (env.OPS_EMAIL_FROM || "PeelPage Monitor <monitor@poyocraft.com>").trim();
  if (resendKey && payload.alertEmail) {
    try {
      const html = `
        <div style="font-family: -apple-system, BlinkMacSystemFont, 'PingFang SC', sans-serif; max-width: 600px; margin: 0 auto; color: #3b332f;">
          <h2 style="margin-bottom: 14px;">${escapeHtml(subject)}</h2>
          <div style="background: #faf7f2; padding: 14px 16px; border-radius: 10px; border: 1px solid #e8dfd3; line-height: 1.65;">
            <p style="margin: 0 0 6px; font-weight: 600;">发生了什么</p>
            <p style="margin: 0 0 12px; white-space: pre-line;">${escapeHtml(whatHappened)}</p>
            <p style="margin: 0 0 6px; font-weight: 600;">你现在该怎么做</p>
            <p style="margin: 0 0 12px; white-space: pre-line;">${escapeHtml(whatToDo)}</p>
            <p style="margin: 0 0 6px; font-weight: 600;">打开哪个页面、操作什么</p>
            <p style="margin: 0; white-space: pre-line;">${escapeHtml(whereToAct)}</p>
          </div>
          <p style="margin-top: 16px;">
            <a href="${escapeHtml(dashboardUrl)}" style="display: inline-block; background: #9b8cc4; color: #ffffff; text-decoration: none; padding: 10px 18px; border-radius: 8px; font-weight: 600;">打开 PeelPage 运维监控看板</a>
          </p>
          <p style="font-size: 12px; color: #7e726b; margin-top: 20px;">发送时间 (UTC)：${new Date().toISOString()}</p>
        </div>
      `;
      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        signal: AbortSignal.timeout(8000),
        headers: {
          Authorization: `Bearer ${resendKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          from: resendFrom,
          to: [payload.alertEmail],
          subject,
          html,
          text: `${subject}\n\n${formattedTextBody}`,
        }),
      });
      if (res.ok) {
        channels.push("resend_email");
      } else {
        const errText = await res.text();
        errors.push(`Resend HTTP ${res.status}: ${errText.slice(0, 120)}`);
      }
    } catch (err) {
      errors.push(`Resend: ${err instanceof Error ? err.message : String(err)}`);
    }
  }

  // Channel 3: Optional generic Webhook (Bark / Feishu / WeCom / Slack).
  const webhookUrl = (env.OPS_ALERT_WEBHOOK_URL || "").trim();
  if (webhookUrl) {
    try {
      const res = await fetch(webhookUrl, {
        method: "POST",
        signal: AbortSignal.timeout(8000),
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          title: subject,
          body: formattedTextBody,
          text: `${subject}\n\n${formattedTextBody}`,
          msg_type: "text",
          content: { text: `${subject}\n\n${formattedTextBody}` },
          alert_key: payload.alertKey,
          severity: payload.severity,
        }),
      });
      if (res.ok) {
        channels.push("webhook");
      } else {
        errors.push(`Webhook HTTP ${res.status}`);
      }
    } catch (err) {
      errors.push(`Webhook: ${err instanceof Error ? err.message : String(err)}`);
    }
  }

  return {
    delivered: channels.length > 0,
    channels,
    errors,
  };
}

export function constantTimeEqualString(a: string, b: string): boolean {
  const hashA = crypto.createHash("sha256").update(a, "utf8").digest();
  const hashB = crypto.createHash("sha256").update(b, "utf8").digest();
  return crypto.timingSafeEqual(hashA, hashB);
}

type GoogleJwk = {
  kid?: string;
  kty?: string;
  alg?: string;
  n?: string;
  e?: string;
};

let jwksCache: { keys: GoogleJwk[]; expiresAtMs: number } | null = null;

async function fetchGoogleJwks(): Promise<GoogleJwk[]> {
  const now = Date.now();
  if (jwksCache && jwksCache.expiresAtMs > now) {
    return jwksCache.keys;
  }
  const res = await fetch("https://www.googleapis.com/oauth2/v3/certs", {
    signal: AbortSignal.timeout(6000),
  });
  if (!res.ok) {
    throw new Error(`JWKS HTTP ${res.status}`);
  }
  const body = (await res.json()) as { keys?: GoogleJwk[] };
  const keys = Array.isArray(body.keys) ? body.keys : [];
  jwksCache = { keys, expiresAtMs: now + 60 * 60 * 1000 };
  return keys;
}

function decodeBase64UrlToBuffer(value: string): Buffer {
  const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = normalized + "=".repeat((4 - (normalized.length % 4)) % 4);
  return Buffer.from(padded, "base64");
}

export async function verifyGoogleOidcJwt(
  bearerToken: string,
  expectedAudience: string,
  expectedEmail: string
): Promise<boolean> {
  if (!bearerToken || !expectedAudience || !expectedEmail) return false;
  const parts = bearerToken.split(".");
  if (parts.length !== 3) return false;
  try {
    const header = JSON.parse(decodeBase64UrlToBuffer(parts[0]).toString("utf8")) as {
      alg?: string;
      kid?: string;
    };
    if (header.alg !== "RS256" || !header.kid) return false;

    const payload = JSON.parse(decodeBase64UrlToBuffer(parts[1]).toString("utf8")) as {
      iss?: string;
      aud?: string;
      exp?: number;
      email?: string;
      email_verified?: boolean;
    };
    const nowSec = Math.floor(Date.now() / 1000);
    if (
      (payload.iss !== "https://accounts.google.com" && payload.iss !== "accounts.google.com") ||
      payload.aud !== expectedAudience ||
      typeof payload.exp !== "number" ||
      payload.exp <= nowSec ||
      payload.email !== expectedEmail ||
      payload.email_verified !== true
    ) {
      return false;
    }

    const keys = await fetchGoogleJwks();
    const matched = keys.find((k) => k.kid === header.kid && k.kty === "RSA");
    if (!matched) return false;

    const publicKey = crypto.createPublicKey({ key: matched as crypto.JsonWebKey, format: "jwk" });
    const signingInput = Buffer.from(`${parts[0]}.${parts[1]}`, "ascii");
    const signature = decodeBase64UrlToBuffer(parts[2]);
    return crypto.verify("RSA-SHA256", signingInput, publicKey, signature);
  } catch {
    return false;
  }
}
