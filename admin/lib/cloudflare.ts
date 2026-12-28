import type { CloudflareMetricsSnapshot } from "./monitor-types";

export async function fetchCloudflareMetrics(
  now: Date = new Date(),
  env: Record<string, string | undefined> = process.env
): Promise<CloudflareMetricsSnapshot> {
  const token = (env.CLOUDFLARE_API_TOKEN || "").trim();
  const accountId = (env.CLOUDFLARE_ACCOUNT_ID || "").trim();
  const bucketName = (env.CLOUDFLARE_R2_BUCKET || "peelpage-assets").trim();
  const zoneId = (env.CLOUDFLARE_ZONE_ID || "").trim();

  const base: CloudflareMetricsSnapshot = {
    configured: Boolean(token && accountId),
    r2BucketName: bucketName,
    r2StorageBytes: null,
    r2ClassAMonth: null,
    r2ClassBMonth: null,
    zoneRequests24h: null,
    zoneCacheHitPercent: null,
    error: null,
  };

  if (!token || !accountId) {
    return base;
  }

  const monthStartIso = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1, 0, 0, 0)).toISOString();
  const dayAgoIso = new Date(now.getTime() - 24 * 3600 * 1000).toISOString();
  const nowIso = now.toISOString();

  const classAActions = new Set([
    "ListBuckets",
    "PutBucket",
    "ListObjects",
    "PutObject",
    "CopyObject",
    "CompleteMultipartUpload",
    "CreateMultipartUpload",
    "LifecycleStorageTierTransition",
    "ListMultipartUploads",
    "UploadPart",
    "UploadPartCopy",
    "ListParts",
    "PutBucketEncryption",
    "PutBucketCors",
    "PutBucketLifecycleConfiguration",
  ]);
  const classBActions = new Set([
    "HeadBucket",
    "HeadObject",
    "GetObject",
    "UsageSummary",
    "GetBucketEncryption",
    "GetBucketLocation",
    "GetBucketCors",
    "GetBucketLifecycleConfiguration",
    "GetBucketNotificationConfiguration",
    "GetBucketSippyConfiguration",
  ]);

  try {
    const query = `
      query PeelPageR2Usage($accountTag: string!, $bucket: string!, $since: Time!, $until: Time!, $storageSince: Time!) {
        viewer {
          accounts(filter: { accountTag: $accountTag }) {
            r2StorageAdaptiveGroups(
              limit: 5
              filter: { bucketName: $bucket, datetime_geq: $storageSince, datetime_leq: $until }
              orderBy: [datetime_DESC]
            ) {
              max {
                payloadSize
                metadataSize
              }
            }
            r2OperationsAdaptiveGroups(
              limit: 50
              filter: { bucketName: $bucket, datetime_geq: $since, datetime_leq: $until }
            ) {
              dimensions {
                actionType
              }
              sum {
                requests
              }
            }
          }
        }
      }
    `;

    const res = await fetch("https://api.cloudflare.com/client/v4/graphql", {
      method: "POST",
      signal: AbortSignal.timeout(8000),
      headers: {
        Authorization: `Bearer ${token}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        query,
        variables: {
          accountTag: accountId,
          bucket: bucketName,
          since: monthStartIso,
          until: nowIso,
          storageSince: dayAgoIso,
        },
      }),
    });

    if (!res.ok) {
      base.error = `Cloudflare API HTTP ${res.status}`;
      return base;
    }

    const payload = (await res.json()) as {
      errors?: Array<{ message?: string }>;
      data?: {
        viewer?: {
          accounts?: Array<{
            r2StorageAdaptiveGroups?: Array<{ max?: { payloadSize?: number; metadataSize?: number } }>;
            r2OperationsAdaptiveGroups?: Array<{
              dimensions?: { actionType?: string };
              sum?: { requests?: number };
            }>;
          }>;
        };
      };
    };

    if (Array.isArray(payload.errors) && payload.errors.length > 0) {
      base.error = payload.errors[0]?.message || "Cloudflare GraphQL 查询失败";
      return base;
    }

    const account = payload.data?.viewer?.accounts?.[0];
    const latestStorage = account?.r2StorageAdaptiveGroups?.[0]?.max;
    if (latestStorage) {
      base.r2StorageBytes =
        Math.max(0, Number(latestStorage.payloadSize || 0)) +
        Math.max(0, Number(latestStorage.metadataSize || 0));
    } else {
      // Fallback to direct R2 usage REST endpoint when GraphQL adaptive groups have no recent bucket sample.
      try {
        const uRes = await fetch(
          `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accountId)}/r2/buckets/${encodeURIComponent(bucketName)}/usage`,
          {
            signal: AbortSignal.timeout(6000),
            headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
          }
        );
        if (uRes.ok) {
          const uJson = (await uRes.json()) as {
            result?: { payloadSize?: string | number; metadataSize?: string | number };
          };
          if (uJson.result) {
            base.r2StorageBytes =
              Math.max(0, Number(uJson.result.payloadSize || 0)) +
              Math.max(0, Number(uJson.result.metadataSize || 0));
          }
        }
      } catch {
        // Non-blocking fallback
      }
    }

    let classA = 0;
    let classB = 0;
    for (const group of account?.r2OperationsAdaptiveGroups ?? []) {
      const action = group.dimensions?.actionType || "";
      const reqs = Math.max(0, Number(group.sum?.requests || 0));
      if (classAActions.has(action)) classA += reqs;
      else if (classBActions.has(action)) classB += reqs;
    }
    base.r2ClassAMonth = classA;
    base.r2ClassBMonth = classB;

    if (zoneId) {
      const zoneQuery = `
        query PeelPageZone24h($zoneTag: string!, $since: Time!, $until: Time!) {
          viewer {
            zones(filter: { zoneTag: $zoneTag }) {
              httpRequests1hGroups(limit: 48, filter: { datetime_geq: $since, datetime_leq: $until }) {
                sum {
                  requests
                  cachedRequests
                }
              }
            }
          }
        }
      `;
      const zRes = await fetch("https://api.cloudflare.com/client/v4/graphql", {
        method: "POST",
        signal: AbortSignal.timeout(8000),
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          query: zoneQuery,
          variables: { zoneTag: zoneId, since: dayAgoIso, until: nowIso },
        }),
      });
      if (zRes.ok) {
        const zData = (await zRes.json()) as {
          data?: {
            viewer?: {
              zones?: Array<{
                httpRequests1hGroups?: Array<{ sum?: { requests?: number; cachedRequests?: number } }>;
              }>;
            };
          };
        };
        const groups = zData.data?.viewer?.zones?.[0]?.httpRequests1hGroups ?? [];
        const totalReqs = groups.reduce((sum, g) => sum + Number(g.sum?.requests || 0), 0);
        const cachedReqs = groups.reduce((sum, g) => sum + Number(g.sum?.cachedRequests || 0), 0);
        base.zoneRequests24h = totalReqs;
        base.zoneCacheHitPercent = totalReqs > 0 ? Number(((cachedReqs / totalReqs) * 100).toFixed(1)) : 100;
      }
    }
  } catch (err) {
    base.error = err instanceof Error ? err.message : String(err);
  }

  return base;
}
