import { SHA256 } from "./layeredRelease";

export const nawawiManifest = "0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7";

export const malikManifest = "653769abcf01d4717904256a1c1c19ee291a427b44df10dde89e807cb66100a9";
const nawawi = { name: "nawawi", locales: ["en", "ru", "es", "tr", "id", "hi", "bn"] } as const;
const malik = {
  name: "malik", locales: ["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es", "pt", "sw", "hi", "bn"],
} as const;

export function meaningIndex(digest: string) {
  if (digest === nawawiManifest) return nawawi;
  if (digest === malikManifest) return malik;
  return null;
}

export type MeaningWorkerBinding = {
  workerVersion: string;
  vectorMutation: string;
  vectorCount: number;
  modelRevision: string;
};

type HostedMeaningScope = MeaningWorkerBinding & {
  manifestSHA256: string;
  grantId: string;
  indexSHA256: string;
  permissionRef: string;
  approvalRevision: string;
  workerHost: string;
  locales: readonly string[];
  invitedGrantIds?: readonly string[];
  expiresAt: number;
};

export function hostedMeaningApproval(scope: {
  manifestSHA256: string; grantId: string; readerGrantId: string; indexSHA256: string; lexicalPermissionRef: string;
}, now: number): HostedMeaningScope | null {
  const configured = process.env.HADITHLY_HOSTED_MEANING_APPROVALS;
  if (!configured || configured.length > 8192) return null;
  try {
    const rows: unknown = JSON.parse(configured);
    if (!Array.isArray(rows) || rows.length > 2) return null;
    const matches = rows.filter(row => row?.manifestSHA256 === scope.manifestSHA256);
    if (matches.length !== 1) return null;
    const row: HostedMeaningScope = matches[0];
    const index = meaningIndex(scope.manifestSHA256);
    if (!index || row.grantId !== scope.grantId || row.indexSHA256 !== scope.indexSHA256 ||
      row.workerHost !== meaningWorker()?.host || !row.workerHost ||
      typeof row.approvalRevision !== "string" || !SHA256.test(row.approvalRevision) ||
      typeof row.modelRevision !== "string" || !SHA256.test(row.modelRevision) ||
      typeof row.workerVersion !== "string" || !uuid.test(row.workerVersion) ||
      typeof row.vectorMutation !== "string" || !uuid.test(row.vectorMutation) ||
      row.vectorCount !== (index.name === "nawawi" ? 42 : 1903) ||
      !Number.isSafeInteger(row.expiresAt) || row.expiresAt <= now ||
      typeof row.permissionRef !== "string" || row.permissionRef.length > 1024 ||
      row.permissionRef !== row.permissionRef.trim() || row.permissionRef === scope.lexicalPermissionRef ||
      !Array.isArray(row.locales) || !row.locales.length || row.locales.length > index.locales.length ||
      new Set(row.locales).size !== row.locales.length ||
      !row.locales.every(locale => index.locales.some(allowed => allowed === locale))) return null;
    const invited = row.invitedGrantIds;
    if (invited !== undefined && (!Array.isArray(invited) || invited.length > 100 ||
      !invited.every(id => typeof id === "string" && id.length > 0 && id.length <= 128) ||
      new Set(invited).size !== invited.length)) return null;
    if (scope.readerGrantId !== scope.grantId && !invited?.includes(scope.readerGrantId)) return null;
    const receipt = new URL(row.permissionRef);
    if (receipt.protocol !== "https:" || receipt.username || receipt.password || receipt.search) return null;
    return {
      manifestSHA256: row.manifestSHA256, grantId: row.grantId, indexSHA256: row.indexSHA256,
      permissionRef: row.permissionRef, approvalRevision: row.approvalRevision, workerHost: row.workerHost,
      locales: row.locales, expiresAt: row.expiresAt, workerVersion: row.workerVersion,
      ...(invited === undefined ? {} : { invitedGrantIds: invited }),
      vectorMutation: row.vectorMutation, vectorCount: row.vectorCount, modelRevision: row.modelRevision,
    };
  } catch {
    return null;
  }
}

const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/;

export const dailyMaximum = 250;

export function meaningWorker() {
  const host = process.env.HADITHLY_MEANING_HOST;
  const token = process.env.HADITHLY_MEANING_TOKEN;
  if (!host || !/^had70-private-[a-z0-9-]+\.[a-z0-9-]+\.workers\.dev$/.test(host) || !token) return null;
  return { host, token };
}

export function selectMatch(matches: unknown, index: NonNullable<ReturnType<typeof meaningIndex>>["name"]): string | null {
  if (!Array.isArray(matches) || matches.length < 2 || matches.length > 5) return null;
  const format = index === "nawawi" ? SHA256 : uuid;
  const ids = new Set<string>();
  let previous = 1;
  for (const match of matches) {
    if (typeof match?.id !== "string" || !format.test(match.id) || ids.has(match.id) ||
      !Number.isFinite(match.score) || match.score > previous || match.score < -1) return null;
    ids.add(match.id);
    previous = match.score;
  }
  const [first, second] = matches;
  const gap = first.score - second.score;
  if (first.score < 0.505 || gap < 0.035) return null;
  return index === "nawawi" ? "fawaz-" + first.id : first.id;
}
