import { AwsClient } from "aws4fetch";
import type { ArtifactReceipt } from "./layeredContentContract";
import { LAYERED_LIMITS } from "./layeredContentContract";
import { SHA256, layeredHostedAccountOnly, storageDigest } from "./layeredRelease";

const keyPrefix = "corpus/v3/by-hash";

function configuration() {
  if (!layeredHostedAccountOnly() || process.env.HADITHLY_LAYERED_R2_ENABLED !== "true") return null;
  const account = process.env.HADITHLY_LAYERED_R2_ACCOUNT;
  const bucket = process.env.HADITHLY_LAYERED_R2_BUCKET;
  const accessKeyId = process.env.HADITHLY_LAYERED_R2_ACCESS_KEY_ID;
  const secretAccessKey = process.env.HADITHLY_LAYERED_R2_SECRET_ACCESS_KEY;
  const sessionToken = process.env.HADITHLY_LAYERED_R2_SESSION_TOKEN;
  if (!account || !/^[a-f0-9]{32}$/.test(account) || !bucket || !/^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/.test(bucket) ||
    !accessKeyId || !secretAccessKey) return null;
  return { endpoint: `https://${account}.r2.cloudflarestorage.com/${bucket}`, accessKeyId, secretAccessKey, sessionToken };
}

export function layeredR2Available(): boolean {
  return configuration() !== null;
}

async function readExact(response: Response, size: number): Promise<Uint8Array<ArrayBuffer> | null> {
  const length = response.headers.get("Content-Length");
  const encoding = response.headers.get("Content-Encoding");
  // Convex can omit Content-Length for a decoded stream. The signed receipt bounds the read.
  if (response.status !== 200 || !response.body || length !== null && length !== String(size) ||
    encoding !== null && encoding !== "identity") {
    await response.body?.cancel();
    return null;
  }
  const data = new Uint8Array(size);
  const reader = response.body.getReader();
  let offset = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) return offset === size ? data : null;
      if (value.length > size - offset) {
        await reader.cancel();
        return null;
      }
      data.set(value, offset);
      offset += value.length;
    }
  } finally {
    reader.releaseLock();
  }
}

export async function readLayeredR2({ sha256, byteSize }: ArtifactReceipt): Promise<Uint8Array<ArrayBuffer> | null> {
  const config = configuration();
  if (!config || !SHA256.test(sha256) || !Number.isSafeInteger(byteSize) ||
    byteSize <= 0 || byteSize > LAYERED_LIMITS.packBytes) return null;
  const client = new AwsClient({
    accessKeyId: config.accessKeyId, secretAccessKey: config.secretAccessKey, service: "s3", region: "auto",
    sessionToken: config.sessionToken,
    retries: 0,
  });
  try {
    const response = await client.fetch(`${config.endpoint}/${keyPrefix}/${sha256}.json`, {
      redirect: "error", headers: { "Accept-Encoding": "identity" }, signal: AbortSignal.timeout(10_000),
    });
    const data = await readExact(response, byteSize);
    if (!data) return null;
    const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", data));
    return btoa(String.fromCharCode(...hash)) === storageDigest(sha256) ? data : null;
  } catch {
    return null;
  }
}
