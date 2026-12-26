const MAX_SEGMENT_LENGTH = 8192;
const MAX_SCOPE_ENTRIES = 512;

function scopeEntries(first: string | undefined, second: string | undefined): string[] | null {
  const segments = [first, second].filter((value): value is string => value !== undefined);
  if (!segments.length || segments.some(value => !value.length || value.length > MAX_SEGMENT_LENGTH)) return null;
  const entries = segments.flatMap(value => value.split(","));
  return entries.length <= MAX_SCOPE_ENTRIES && entries.every(Boolean) ? entries : null;
}

export function parseLocalQaGrants(first: string | undefined, second: string | undefined): ReadonlyMap<string, string> | null {
  const entries = scopeEntries(first, second);
  if (!entries) return null;
  const grants = new Map<string, string>();
  for (const value of entries) {
    const [collectionId, grantId, extra] = value.split(":");
    if (!/^[a-z0-9][a-z0-9-]{0,79}$/.test(collectionId) || !grantId || !/^[a-zA-Z0-9;_-]{1,128}$/.test(grantId) ||
      extra !== undefined || grants.has(grantId)) return null;
    grants.set(grantId, collectionId);
  }
  return grants;
}

export function parseLocalManifestDigests(first: string | undefined, second: string | undefined): ReadonlySet<string> | null {
  const entries = scopeEntries(first, second);
  if (!entries || entries.some(value => !/^[a-f0-9]{64}$/.test(value)) || new Set(entries).size !== entries.length) return null;
  return new Set(entries);
}
