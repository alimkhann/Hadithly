import { canonicalizeLocaleTag } from "./preferences";

export const MIB = 1024 * 1024;
export const HOSTED_MEDIA_LIMIT = 25 * MIB;
export const LOCAL_MEDIA_LIMIT = 19 * MIB;
export const MAX_METADATA_BYTES = 16 * 1024;
export const LOCAL_MEDIA_STORAGE_TYPE = "application/x-hadithly-feedback-media";
const MAX_MP4_TABLE = 100_000;
export const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export const sha256 = /^[0-9a-f]{64}$/;
export const objectKey = (reportId: string, attemptId: string, index: number) => "feedback/v1/" + reportId + "/" + attemptId + "/" + index;
export type ImageMime = "image/png" | "image/jpeg";
export type VideoMime = "video/mp4" | "video/quicktime";
export type Attachment = { kind: "image"; mimeType: ImageMime; byteSize: number }
  | { kind: "video"; mimeType: VideoMime; byteSize: number };
export type TranslationFeedback =
  | { kind: "manual"; collection: string; reference: string; language: string }
  | { kind: "layered"; collectionId: string; canonicalId: string; language: string;
      arabicManifestSHA256: string; translationManifestSHA256: string }
  | { kind: "legacy"; translationId: string; language: string };
export type FeedbackMetadata = { version: 1; requestId: string; installId: string; platform: "ios" | "android";
  appVersion: string; text: string; consent: true; attachments: Attachment[] } &
  ({ kind?: never; subject?: never; translation?: never } |
    { kind: "general"; subject: string; translation?: never } |
    { kind: "translation"; subject?: never; translation: TranslationFeedback });
export type VerifiedAttachment = Attachment & { sha256: string };
export type FeedbackPayload = { metadata: FeedbackMetadata; attachments: VerifiedAttachment[]; bytes: Uint8Array[]; fingerprint: string };
export type Rejection = "invalid" | "unauthorized" | "conflict" | "too_large" | "unsupported_media" | "rate_limited" | "reference_unavailable" | "unavailable";
export class FeedbackError extends Error {
  constructor(readonly status: number, readonly code: Rejection) { super(code); }
}

function reject(status = 400, code: Rejection = "invalid"): never { throw new FeedbackError(status, code); }
const plain = (v: unknown): v is Record<string, unknown> => v !== null && typeof v === "object" && !Array.isArray(v);
const exactKeys = (v: object, keys: string) => Object.keys(v).sort().join(",") === keys;
const ascii = (s: string, limit: number) => s.length >= 1 && s.length <= limit && /^[\x20-\x7e]+$/.test(s);
export async function hashBytes(bytes: Uint8Array): Promise<string> {
  const buffer = Uint8Array.from(bytes);
  return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", buffer)), x => x.toString(16).padStart(2, "0")).join("");
}
const textBytes = (value: string) => new TextEncoder().encode(value);

export function normalizeGeneralFeedback(subject: unknown, message: string): { kind: "general"; subject: string; text: string } {
  if (typeof subject !== "string" || !subject.trim() || /[\x00-\x1f\x7f-\x9f\u2028\u2029]/.test(subject) ||
    /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(message) ||
    /[\ud800-\udfff]/u.test(subject) || /[\ud800-\udfff]/u.test(message)) reject();
  const normalized = subject.trim();
  if (!message.trim() || Array.from(normalized).length > 120 ||
    Array.from(normalized).length + 2 + Array.from(message.trim()).length > 2000) reject();
  return { kind: "general", subject: normalized, text: message.trim() };
}

export function normalizeTranslationFeedback(value: unknown): TranslationFeedback {
  if (!plain(value) || typeof value.language !== "string" ||
    canonicalizeLocaleTag(value.language) !== value.language) reject();
  const language = value.language;
  if (value.kind === "manual" && exactKeys(value, "collection,kind,language,reference")) {
    const label = (input: unknown) => {
      if (typeof input !== "string" || !input.trim() || Array.from(input.trim()).length > 120 ||
        /[\x00-\x1f\x7f-\x9f\u2028\u2029]/.test(input) || /[\ud800-\udfff]/u.test(input)) reject();
      return input.trim();
    };
    return { kind: "manual", collection: label(value.collection), reference: label(value.reference), language };
  }
  const id = (input: unknown): input is string => typeof input === "string" && /^[a-z0-9][a-z0-9-]{0,79}$/.test(input);
  if (value.kind === "layered" && exactKeys(value, "arabicManifestSHA256,canonicalId,collectionId,kind,language,translationManifestSHA256") &&
    id(value.collectionId) && id(value.canonicalId) && typeof value.arabicManifestSHA256 === "string" &&
    sha256.test(value.arabicManifestSHA256) && typeof value.translationManifestSHA256 === "string" &&
    sha256.test(value.translationManifestSHA256) && language !== "ar") {
    return { kind: "layered", collectionId: value.collectionId, canonicalId: value.canonicalId, language,
      arabicManifestSHA256: value.arabicManifestSHA256, translationManifestSHA256: value.translationManifestSHA256 };
  }
  if (value.kind === "legacy" && exactKeys(value, "kind,language,translationId") &&
    typeof value.translationId === "string" && /^[a-zA-Z0-9;_-]{1,128}$/.test(value.translationId)) {
    return { kind: "legacy", translationId: value.translationId, language };
  }
  return reject();
}
export function parseMetadata(value: unknown, totalLimit: number): FeedbackMetadata {
  if (!plain(value)) reject();
  const general = exactKeys(value, "appVersion,attachments,consent,installId,kind,platform,requestId,subject,text,version");
  const translation = exactKeys(value, "appVersion,attachments,consent,installId,kind,platform,requestId,text,translation,version");
  if (!general && !translation && !exactKeys(value, "appVersion,attachments,consent,installId,platform,requestId,text,version")) reject();
  const { version, requestId, installId, platform, appVersion, text, consent, attachments } = value;
  if (version !== 1 || typeof requestId !== "string" || !uuid.test(requestId) ||
    typeof installId !== "string" || !uuid.test(installId) || (platform !== "ios" && platform !== "android") ||
    typeof appVersion !== "string" || !ascii(appVersion, 64) || typeof text !== "string" ||
    !text.trim() || Array.from(text).length > 2000 || /[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/.test(text) ||
    consent !== true || !Array.isArray(attachments) || attachments.length > 4) reject();
  if (general && (value.kind !== "general" || attachments.length !== 0) ||
    translation && (value.kind !== "translation" || attachments.length !== 0 || /[\ud800-\udfff]/u.test(text))) reject();
  const accepted: Attachment[] = [];
  let images = 0, videos = 0, total = 0;
  for (const a of attachments) {
    if (!plain(a) || !exactKeys(a, "byteSize,kind,mimeType") || typeof a.byteSize !== "number" ||
      !Number.isSafeInteger(a.byteSize) || a.byteSize <= 0) reject();
    if (a.kind === "image" && (a.mimeType === "image/png" || a.mimeType === "image/jpeg")) {
      if (++images > 3 || a.byteSize > 4 * MIB) reject(413, "too_large");
      accepted.push({ kind: a.kind, mimeType: a.mimeType, byteSize: a.byteSize });
    } else if (a.kind === "video" && (a.mimeType === "video/mp4" || a.mimeType === "video/quicktime")) {
      if (++videos > 1 || a.byteSize > 15 * MIB) reject(413, "too_large");
      accepted.push({ kind: a.kind, mimeType: a.mimeType, byteSize: a.byteSize });
    } else reject(415, "unsupported_media");
    total += a.byteSize;
  }
  if (total > totalLimit) reject(413, "too_large");
  const common = { version, requestId: requestId.toLowerCase(), installId: installId.toLowerCase(), platform, appVersion,
    text: text.trim(), consent, attachments: accepted } as const;
  return general ? { ...common, ...normalizeGeneralFeedback(value.subject, common.text) }
    : translation ? { ...common, kind: "translation", translation: normalizeTranslationFeedback(value.translation) } : common;
}

export async function readBoundedBytes(request: Request, limit: number): Promise<Uint8Array> {
  const header = request.headers.get("content-length");
  if (header !== null && (!/^\d{1,10}$/.test(header) || Number(header) > limit)) reject(413, "too_large");
  if (request.headers.has("content-encoding") || !request.body) reject();
  const reader = request.body.getReader();
  const known = header === null ? undefined : new Uint8Array(Number(header));
  const chunks: Uint8Array[] = [];
  let count = 0;
  try {
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      const next = count + chunk.value.byteLength;
      if (next > limit || known && next > known.length) { await reader.cancel(); reject(413, "too_large"); }
      if (known) known.set(chunk.value, count);
      else chunks.push(chunk.value);
      count = next;
    }
  } finally { reader.releaseLock(); }
  if (known) { if (known.length !== count) reject(); return known; }
  const result = new Uint8Array(count); let offset = 0;
  for (const c of chunks) { result.set(c, offset); offset += c.length; }
  return result;
}

const decoder = new TextDecoder("utf-8", { fatal: true });
const matches = (bytes: Uint8Array, start: number, marker: Uint8Array) =>
  start >= 0 && start + marker.length <= bytes.length && marker.every((b, i) => bytes[start + i] === b);
function find(bytes: Uint8Array, marker: Uint8Array, start: number): number {
  for (let i = bytes.indexOf(marker[0], start); i >= 0; i = bytes.indexOf(marker[0], i + 1)) {
    if (matches(bytes, i, marker)) return i;
  }
  return -1;
}
type Part = { name: string; mime?: string; bytes: Uint8Array };
function multipart(contentType: string, bytes: Uint8Array): Part[] {
  const match = /^multipart\/form-data;\s*boundary=(?:"([A-Za-z0-9'()+_,.\/:=?-]{1,70})"|([A-Za-z0-9'()+_,.\/:=?-]{1,70}))$/i.exec(contentType);
  if (!match) reject();
  const initial = textBytes("--" + (match[1] ?? match[2]) + "\r\n");
  const delimiter = textBytes("\r\n--" + (match[1] ?? match[2]));
  const endHeaders = textBytes("\r\n\r\n");
  if (!matches(bytes, 0, initial)) reject();
  const parts: Part[] = [];
  let cursor = initial.length;
  const names = new Set<string>();
  for (;;) {
    const headersEnd = find(bytes, endHeaders, cursor);
    if (headersEnd < cursor || headersEnd - cursor > 1024 || parts.length >= 5) reject();
    let headers: string;
    try { headers = decoder.decode(bytes.subarray(cursor, headersEnd)); } catch { return reject(); }
    const fields = new Map<string, string>();
    for (const line of headers.split("\r\n")) {
      const colon = line.indexOf(":");
      const name = line.slice(0, colon).toLowerCase(), val = line.slice(colon + 1).trim();
      if (colon < 1 || !["content-disposition", "content-type"].includes(name) || fields.has(name) || !ascii(val, 512)) reject();
      fields.set(name, val);
    }
    const disposition = /^form-data;\s*name="(metadata|attachment[0-3])"(?:;\s*filename="[^"\x00-\x1f]{0,200}")?$/i.exec(fields.get("content-disposition") ?? "");
    if (!disposition || names.has(disposition[1])) reject();
    names.add(disposition[1]);
    const contentStart = headersEnd + endHeaders.length;
    let end = find(bytes, delimiter, contentStart);
    while (end !== -1 && !matches(bytes, end + delimiter.length, textBytes("--")) &&
        !matches(bytes, end + delimiter.length, textBytes("\r\n"))) {
      end = find(bytes, delimiter, end + 1);
    }
    if (end < contentStart) reject();
    parts.push({ name: disposition[1], mime: fields.get("content-type"), bytes: bytes.subarray(contentStart, end) });
    const next = end + delimiter.length;
    if (matches(bytes, next, textBytes("--"))) {
      if (next + 2 !== bytes.length && (next + 4 !== bytes.length || !matches(bytes, next + 2, textBytes("\r\n")))) reject();
      return parts;
    }
    cursor = next + 2;
  }
}

const maxImagePixels = 40_000_000;
const dimensions = (w: number, h: number) => w > 0 && h > 0 && w <= 12_000 && h <= 12_000 && w * h <= maxImagePixels;

const crcTable = Uint32Array.from({ length: 256 }, (_, index) => {
  let crc = index;
  for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0);
  return crc >>> 0;
});
function png(bytes: Uint8Array): boolean {
  if (!matches(bytes, 0, Uint8Array.from([137, 80, 78, 71, 13, 10, 26, 10]))) return false;
  const d = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let cursor = 8, chunks = 0, idat = false;
  while (cursor + 12 <= bytes.length && ++chunks <= MAX_MP4_TABLE) {
    const size = d.getUint32(cursor);
    const type = String.fromCharCode(...bytes.subarray(cursor + 4, cursor + 8));
    if (size > bytes.length - cursor - 12 || !/^[A-Za-z]{4}$/.test(type)) return false;
    if (chunks === 1 && (type !== "IHDR" || size !== 13 || !dimensions(d.getUint32(cursor + 8), d.getUint32(cursor + 12)))) return false;
    let crc = 0xffffffff;
    for (let i = cursor + 4; i < cursor + 8 + size; i++) crc = (crc >>> 8) ^ crcTable[(crc ^ bytes[i]) & 255];
    if (((crc ^ 0xffffffff) >>> 0) !== d.getUint32(cursor + 8 + size)) return false;
    if (type === "IHDR" && chunks !== 1) return false;
    if (type === "IDAT") idat = true;
    cursor += size + 12;
    if (type === "IEND") return size === 0 && idat && cursor === bytes.length;
  }
  return false;
}

function jpeg(bytes: Uint8Array): boolean {
  if (bytes.length < 12 || bytes[0] !== 255 || bytes[1] !== 216) return false;
  const d = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let cursor = 2, frames = 0, scans = 0;
  while (cursor < bytes.length) {
    if (bytes[cursor++] !== 255) return false;
    while (bytes[cursor] === 255) cursor++;
    const marker = bytes[cursor++];
    if (marker === 217) return frames === 1 && scans > 0 && cursor === bytes.length;
    if (marker === undefined || marker === 0 || marker === 216 || marker >= 208 && marker <= 215 || cursor + 2 > bytes.length) return false;
    const len = d.getUint16(cursor);
    if (len < 2 || cursor + len > bytes.length) return false;
    if ([192, 193, 194].includes(marker)) {
      if (++frames !== 1 || len < 8 || !dimensions(d.getUint16(cursor + 5), d.getUint16(cursor + 3))) return false;
    }
    cursor += len;
    if (marker === 218) {
      scans++;
      for (;;) {
        cursor = bytes.indexOf(255, cursor);
        if (cursor < 0 || cursor + 1 >= bytes.length) return false;
        const next = bytes[cursor + 1];
        if (next !== 0 && !(next >= 208 && next <= 215)) break;
        cursor += 2;
      }
    }
  }
  return false;
}

type Box = { type: string; offset: number; end: number };
function boxes(bytes: Uint8Array, start: number, end: number): Box[] {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const out: Box[] = [];
  while (start < end) {
    if (end - start < 8 || out.length >= MAX_MP4_TABLE) reject(415, "unsupported_media");
    const type = String.fromCharCode(...bytes.subarray(start + 4, start + 8));
    let size = view.getUint32(start), header = 8;
    if (size === 1) {
      if (end - start < 16) reject(415, "unsupported_media");
      size = Number(view.getBigUint64(start + 8)); header = 16;
    } else if (size === 0) size = end - start;
    if (!Number.isSafeInteger(size) || size < header || size > end - start) reject(415, "unsupported_media");
    out.push({ type, offset: start + header, end: start + size });
    start += size;
  }
  return out;
}

function one(all: Box[], type: string): Box {
  const found = all.filter(x => x.type === type);
  if (found.length !== 1) reject(415, "unsupported_media");
  return found[0];
}

function video(bytes: Uint8Array, mime: VideoMime): boolean {
  const d = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const top = boxes(bytes, 0, bytes.length);
  const ft = one(top, "ftyp"), movie = one(top, "moov");
  if (top.some(x => x.type === "moof") || ft.end - ft.offset < 8 || (ft.end - ft.offset) % 4 !== 0) return false;
  const brand = String.fromCharCode(...bytes.subarray(ft.offset, ft.offset + 4));
  if (mime === "video/quicktime" ? brand !== "qt  " : !["isom", "iso2", "mp41", "mp42", "avc1", "M4V ", "MSNV", "iso5", "iso6"].includes(brand)) return false;
  const data = top.filter(x => x.type === "mdat");
  if (!data.length || data.every(x => x.end <= x.offset)) return false;
  function timing(b: Box): { scale: number; duration: number } {
    const version = bytes[b.offset], v1 = version === 1;
    if ((version !== 0 && !v1) || b.end - b.offset < (v1 ? 32 : 20)) reject(415, "unsupported_media");
    const scale = d.getUint32(b.offset + (v1 ? 20 : 12));
    const duration = v1 ? Number(d.getBigUint64(b.offset + 24)) : d.getUint32(b.offset + 16);
    if (!scale || !Number.isSafeInteger(duration) || duration <= 0 || duration / scale > 30) reject(415, "unsupported_media");
    return { scale, duration };
  }
  function table(b: Box, rowBytes: number): { start: number; count: number } {
    if (b.end - b.offset < 8 || d.getUint32(b.offset) !== 0) reject(415, "unsupported_media");
    const count = d.getUint32(b.offset + 4), start = b.offset + 8;
    if (!count || count > MAX_MP4_TABLE || start + count * rowBytes !== b.end) reject(415, "unsupported_media");
    return { start, count };
  }
  const children = boxes(bytes, movie.offset, movie.end);
  if (children.some(b => b.type === "mvex")) return false;
  const movieTime = timing(one(children, "mvhd"));
  let videoTracks = 0;
  const tracks = children.filter(b => b.type === "trak");
  if (!tracks.length || tracks.length > 4) return false;
  for (const t of tracks) {
    const track = boxes(bytes, t.offset, t.end);
    const tkhd = one(track, "tkhd"), trackV1 = bytes[tkhd.offset] === 1;
    const durationOffset = trackV1 ? 28 : 20;
    if ((!trackV1 && bytes[tkhd.offset] !== 0) || tkhd.end - tkhd.offset < durationOffset + (trackV1 ? 8 : 4)) return false;
    const trackDuration = trackV1 ? Number(d.getBigUint64(tkhd.offset + durationOffset)) : d.getUint32(tkhd.offset + durationOffset);
    if (!Number.isSafeInteger(trackDuration) || trackDuration <= 0 || trackDuration > movieTime.duration) return false;
    const edits = track.filter(x => x.type === "edts");
    if (edits.length > 1) return false;
    if (edits.length) {
      const elst = one(boxes(bytes, edits[0].offset, edits[0].end), "elst");
      const version = bytes[elst.offset], width = version === 1 ? 20 : 12;
      if ((version !== 0 && version !== 1) || elst.end - elst.offset < 8) return false;
      const count = d.getUint32(elst.offset + 4);
      if (!count || count > 1000 || elst.offset + 8 + count * width !== elst.end) return false;
      let total = 0;
      for (let i = 0; i < count; i++) {
        const p = elst.offset + 8 + i * width;
        const duration = version === 1 ? Number(d.getBigUint64(p)) : d.getUint32(p);
        const rate = d.getUint32(p + width - 4);
        if (!Number.isSafeInteger(duration) || rate !== 0x10000) return false;
        total += duration;
      }
      if (total !== trackDuration) return false;
    }
    const mdia = one(track, "mdia");
    const media = boxes(bytes, mdia.offset, mdia.end);
    const { scale, duration } = timing(one(media, "mdhd"));
    const handler = one(media, "hdlr");
    if (handler.end - handler.offset < 12) return false;
    const kind = String.fromCharCode(...bytes.subarray(handler.offset + 8, handler.offset + 12));
    if (kind === "vide") videoTracks++;
    else if (kind !== "soun") return false;
    const minf = one(media, "minf");
    const minChildren = boxes(bytes, minf.offset, minf.end);
    const dinf = one(minChildren, "dinf"), dref = one(boxes(bytes, dinf.offset, dinf.end), "dref");
    if (dref.end - dref.offset < 8 || d.getUint32(dref.offset) !== 0 || d.getUint32(dref.offset + 4) !== 1) return false;
    const references = boxes(bytes, dref.offset + 8, dref.end);
    if (references.length !== 1 || references[0].type !== "url " || references[0].end - references[0].offset !== 4 ||
      d.getUint32(references[0].offset) !== 1) return false;
    const stbl = one(minChildren, "stbl");
    const tables = boxes(bytes, stbl.offset, stbl.end);
    const stsd = one(tables, "stsd");
    if (stsd.end - stsd.offset < 8 || d.getUint32(stsd.offset) !== 0 || d.getUint32(stsd.offset + 4) !== 1) return false;
    const sampleEntries = boxes(bytes, stsd.offset + 8, stsd.end);
    if (sampleEntries.length !== 1) return false;
    const sampleEntry = sampleEntries[0];
    if (sampleEntry.end - sampleEntry.offset < 8 || d.getUint16(sampleEntry.offset + 6) !== 1) return false;
    let nalBytes = 0, hevc = false, sawPicture = false;
    if (kind === "vide") {
      if (!["avc1", "avc3", "hvc1", "hev1"].includes(sampleEntry.type) || sampleEntry.end - sampleEntry.offset < 78 ||
        !dimensions(d.getUint16(sampleEntry.offset + 24), d.getUint16(sampleEntry.offset + 26))) return false;
      hevc = sampleEntry.type === "hvc1" || sampleEntry.type === "hev1";
      const config = one(boxes(bytes, sampleEntry.offset + 78, sampleEntry.end), hevc ? "hvcC" : "avcC");
      const lengthOffset = hevc ? 21 : 4;
      if (config.end - config.offset <= lengthOffset || bytes[config.offset] !== 1) return false;
      nalBytes = (bytes[config.offset + lengthOffset] & 3) + 1;
      if (nalBytes === 3) return false;
    } else if (!["mp4a", "alac", "sowt", "twos", "lpcm", "ac-3", "ec-3", "Opus"].includes(sampleEntry.type)) return false;
    const stts = table(one(tables, "stts"), 8);
    let samples = 0, ticks = 0;
    for (let i = 0; i < stts.count; i++) {
      const count = d.getUint32(stts.start + i * 8), delta = d.getUint32(stts.start + i * 8 + 4);
      if (!count || !delta) return false;
      samples += count; ticks += count * delta;
      if (samples > MAX_MP4_TABLE || !Number.isSafeInteger(ticks)) return false;
    }
    if (ticks !== duration || ticks / scale > 30) return false;
    const stsz = one(tables, "stsz");
    if (stsz.end - stsz.offset < 12 || d.getUint32(stsz.offset) !== 0 || d.getUint32(stsz.offset + 8) !== samples) return false;
    const fixed = d.getUint32(stsz.offset + 4);
    if (stsz.end - stsz.offset !== 12 + (fixed ? 0 : samples * 4)) return false;
    const off32 = tables.filter(x => x.type === "stco"), off64 = tables.filter(x => x.type === "co64");
    if (off32.length + off64.length !== 1) return false;
    const wide = off64.length === 1, off = table(wide ? off64[0] : off32[0], wide ? 8 : 4);
    const stsc = table(one(tables, "stsc"), 12);
    let sample = 0, row = 0, lastChunk = 0;
    for (let i = 0; i < stsc.count; i++) {
      const chunk = d.getUint32(stsc.start + 12 * i);
      if (chunk <= lastChunk || chunk > off.count || i === 0 && chunk !== 1 || !d.getUint32(stsc.start + 12 * i + 4) ||
        d.getUint32(stsc.start + 12 * i + 8) !== 1) return false;
      lastChunk = chunk;
    }
    for (let i = 1; i <= off.count; i++) {
      if (row + 1 < stsc.count && d.getUint32(stsc.start + 12 * (row + 1)) === i) row++;
      const n = d.getUint32(stsc.start + row * 12 + 4);
      if (n > samples - sample) return false;
      const start = wide ? Number(d.getBigUint64(off.start + (i - 1) * 8)) : d.getUint32(off.start + (i - 1) * 4);
      if (!Number.isSafeInteger(start)) return false;
      let size = 0;
      for (let j = 0; j < n; j++, sample++) {
        const b = fixed || d.getUint32(stsz.offset + 12 + 4 * sample);
        const from = start + size, to = from + b;
        if (!b || !data.some(box => from >= box.offset && to <= box.end)) return false;
        if (kind === "vide") {
          let cursor = from;
          while (cursor < to) {
            if (to - cursor < nalBytes) return false;
            let length = 0;
            for (let k = 0; k < nalBytes; k++) length = length * 256 + bytes[cursor++];
            if (length < (hevc ? 2 : 1) || length > to - cursor || bytes[cursor] & 128) return false;
            const type = hevc ? (bytes[cursor] >> 1) & 63 : bytes[cursor] & 31;
            if (hevc ? type <= 31 : type >= 1 && type <= 5) sawPicture = true;
            cursor += length;
          }
        }
        size += b;
      }
    }
    if (sample !== samples || kind === "vide" && !sawPicture) return false;
  }
  return videoTracks === 1;
}

export function validMedia(a: Attachment, bytes: Uint8Array): boolean {
  if (bytes.length !== a.byteSize) return false;
  try {
    return a.mimeType === "image/png" ? png(bytes) : a.mimeType === "image/jpeg" ? jpeg(bytes) :
      video(bytes, a.mimeType);
  } catch { return false; }
}

export async function parseFeedbackRequest(request: Request, limit: number): Promise<FeedbackPayload> {
  const bytes = await readBoundedBytes(request, limit + MAX_METADATA_BYTES + 8 * 1024);
  const parts = multipart(request.headers.get("content-type") ?? "", bytes);
  const metadataPart = parts.find(x => x.name === "metadata");
  if (!metadataPart || metadataPart.bytes.length > MAX_METADATA_BYTES || metadataPart.mime && !/^(?:text\/plain|application\/json)(?:;\s*charset=utf-8)?$/i.test(metadataPart.mime)) reject();
  let value: unknown;
  try { value = JSON.parse(decoder.decode(metadataPart.bytes)); } catch { return reject(); }
  const metadata = parseMetadata(value, limit);
  if (parts.length !== metadata.attachments.length + 1) reject();
  const attachments: VerifiedAttachment[] = [], media: Uint8Array[] = [];
  for (const [i, a] of metadata.attachments.entries()) {
    const part = parts.find(p => p.name === "attachment" + i);
    if (!part || part.mime !== a.mimeType || !validMedia(a, part.bytes)) reject(415, "unsupported_media");
    media.push(part.bytes);
    attachments.push({ ...a, sha256: await hashBytes(part.bytes) });
  }
  return { metadata, attachments, bytes: media, fingerprint: await feedbackFingerprint(metadata, attachments) };
}

export async function feedbackFingerprint(metadata: FeedbackMetadata, attachments: VerifiedAttachment[]): Promise<string> {
  return hashBytes(textBytes(JSON.stringify({ ...metadata, attachments })));
}

export function feedbackReply(status: number, value: object): Response {
  return Response.json(value, { status, headers: { "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff" } });
}
export function feedbackFailure(error: unknown): Response {
  const e = error instanceof FeedbackError ? error : new FeedbackError(503, "unavailable");
  return feedbackReply(e.status, { status: "rejected", code: e.code });
}
