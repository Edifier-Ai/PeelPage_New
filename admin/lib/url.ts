export type QueryParams = Record<string, string | undefined>;

export function buildHref(base: string, params: QueryParams, overrides: QueryParams = {}): string {
  const merged: QueryParams = { ...params, ...overrides };
  const search = new URLSearchParams();
  for (const [key, value] of Object.entries(merged)) {
    if (value === undefined || value === "") continue;
    if (key === "edit" || key === "new") {
      if (!(key in overrides)) continue;
    }
    search.set(key, value);
  }
  const qs = search.toString();
  return qs ? `${base}?${qs}` : base;
}

export function matchesQuery(query: string, ...fields: Array<string | null | undefined>): boolean {
  const q = query.trim().toLowerCase();
  if (!q) return true;
  return fields.some((field) => (field || "").toLowerCase().includes(q));
}
