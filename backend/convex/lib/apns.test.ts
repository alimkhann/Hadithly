import { createSign, generateKeyPairSync, verify } from "node:crypto";
import { EventEmitter } from "node:events";
import * as http2 from "node:http2";
import { afterEach, describe, expect, test, vi } from "vitest";
import { derSignatureToRaw, sendApnsPush } from "./apns";

vi.mock("node:http2", async importOriginal => ({ ...await importOriginal<typeof http2>(), connect: vi.fn() }));
afterEach(() => { vi.unstubAllEnvs(); vi.restoreAllMocks(); vi.mocked(http2.connect).mockReset(); });

test.each([false, true])("APNs signs a verifiable provider token with escaped PEM = %s", async escaped => {
  const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
  const pem = privateKey.export({ format: "pem", type: "pkcs8" }).toString();
  vi.stubEnv("APNS_KEY_ID", "fixture-key");
  vi.stubEnv("APNS_TEAM_ID", "fixture-team");
  vi.stubEnv("APNS_ENVIRONMENT", "sandbox");
  vi.stubEnv("APNS_PRIVATE_KEY", escaped ? pem.replace(/\n/g, "\\n") : pem);
  const now = 1_700_000_000_123;
  vi.spyOn(Date, "now").mockReturnValue(now);
  let authorization: string | undefined;
  const request = Object.assign(new EventEmitter(), {
    setEncoding: vi.fn(),
    end: () => { request.emit("response", { ":status": 200 }); request.emit("end"); },
  });
  const session = Object.assign(new EventEmitter(), {
    close: vi.fn(),
    request: (headers: http2.OutgoingHttpHeaders) => {
      authorization = String(headers[http2.constants.HTTP2_HEADER_AUTHORIZATION]);
      return request;
    },
  });
  vi.mocked(http2.connect).mockReturnValueOnce(session as unknown as ReturnType<typeof http2.connect>);
  await expect(sendApnsPush("fixture-device", { alert: { title: "Fixture", body: "Daily" } })).resolves.toBe(200);
  expect(http2.connect).toHaveBeenCalledOnce();
  if (!authorization?.startsWith("bearer ")) throw new Error("Missing provider token");
  const [header, claims, signature] = authorization.slice("bearer ".length).split(".");
  expect(JSON.parse(Buffer.from(header, "base64url").toString())).toEqual({ alg: "ES256", kid: "fixture-key" });
  expect(JSON.parse(Buffer.from(claims, "base64url").toString())).toEqual({ iss: "fixture-team", iat: 1_700_000_000 });
  const raw = Buffer.from(signature, "base64url");
  expect(raw).toHaveLength(64);
  expect(verify("sha256", Buffer.from(`${header}.${claims}`), { key: publicKey, dsaEncoding: "ieee-p1363" }, raw)).toBe(true);
});

describe("derSignatureToRaw", () => {
  test("produces verifiable raw signatures across padded and unpadded values", () => {
    const { privateKey, publicKey } = generateKeyPairSync("ec", {
      namedCurve: "P-256",
    });
    // ~75% of P-256 signatures carry a DER leading zero in r or s; the old
    // copy assumed ≤32 bytes and crashed with "targetStart out of range".
    for (let i = 0; i < 50; i += 1) {
      const data = Buffer.from(`daily-hadith-${i}`);
      const der = createSign("SHA256").update(data).sign(privateKey);
      const raw = derSignatureToRaw(der);
      expect(raw).toHaveLength(64);
      const ok = verify("sha256", data, {
        key: publicKey,
        dsaEncoding: "ieee-p1363",
      }, raw);
      expect(ok).toBe(true);
    }
  });

  test("rejects malformed encodings", () => {
    expect(() => derSignatureToRaw(Buffer.from([0x31, 0x00]))).toThrow();
  });
});
