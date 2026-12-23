import { GoogleGenAI, ThinkingLevel, Type } from "@google/genai";
import { createHash, randomInt } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const [directory, ...locales] = process.argv.slice(2);
const frozen = readFileSync(join(directory, "freeze.json"), "utf8");
const sha = text => createHash("sha256").update(text).digest("hex");
if (sha(frozen) !== "7d081eaab0f328b268a5929ae8bcd397e9679520c63949e3e53e3efa772ec014" ||
    process.env.CONVEX_DEPLOYMENT !== "dev:festive-cobra-664" || locales.length > 3) throw Error("Unexpected benchmark");
const { groups, targets } = JSON.parse(frozen);
const key = readFileSync(0, "utf8").trim();
if (!key) throw Error("Missing development key");
const ai = new GoogleGenAI({ apiKey: key });
const model = "gemini-3.1-flash-lite";
const folder = join(directory, "review");
mkdirSync(folder, { recursive: true, mode: 0o700 });
const labels = ["A", "B"];
const assessment = {
  type: Type.OBJECT, required: ["severity", "category", "source", "target", "reason"],
  properties: {
    severity: { type: Type.STRING, enum: ["none", "minor", "major", "critical"] },
    category: { type: Type.STRING }, source: { type: Type.STRING },
    target: { type: Type.STRING }, reason: { type: Type.STRING },
  },
};
const instructions = JSON.parse(readFileSync(new URL("./translation-review-prompt.json", import.meta.url), "utf8"));
const tasks = [];
for (const locale of locales) {
  if (!targets.includes(locale)) throw Error("Unknown target");
  for (const [id, group] of Object.entries(groups)) {
    if (group.split !== "holdout") continue;
    for (const kind of ["hadith", "explanation"]) {
      const path = join(folder, [id, locale, kind, "json"].join("."));
      const prior = existsSync(path) && JSON.parse(readFileSync(path, "utf8"));
      const pair = [0, 1].map(arm => join(directory, "holdout", [id, locale, kind, arm, "json"].join(".")));
      if (!pair.every(file => existsSync(file))) continue;
      const records = pair.map(file => JSON.parse(readFileSync(file, "utf8")));
      if (records.some(r => r.state === "unknown" || !r.raw)) continue;
      const first = randomInt(2);
      const arms = prior ? prior.arms : [first, 1 - first];
      const [A, B] = arms.map(i => JSON.parse(records[i].raw).translation);
      const input = { locale, kind, arabic: group[kind], A, B };
      const contents = [...instructions, JSON.stringify(input)].join("\n");
      if (prior) {
        if (prior.digest !== sha(contents) || prior.model !== model || !prior.raw) throw Error("Stale or incomplete review");
        continue;
      }
      tasks.push(async () => {
        const receipt = { arms, model, digest: sha(contents) };
        writeFileSync(path, JSON.stringify(receipt), { flag: "wx", mode: 0o600 });
        const start = Date.now();
        const response = await ai.models.generateContent({
          model, contents, config: {
            maxOutputTokens: 1800, thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
            httpOptions: { timeout: 45000, retryOptions: { attempts: 1 } },
            responseMimeType: "application/json", responseSchema: {
              type: Type.OBJECT, required: labels, properties: { A: assessment, B: assessment },
            },
          },
        });
        const metadata = response.usageMetadata;
        writeFileSync(path, JSON.stringify({ ...receipt, metadata, durationMs: Date.now() - start,
          raw: response.text, finish: response.candidates?.[0]?.finishReason, version: response.modelVersion }));
      });
    }
  }
}
console.log(tasks.length, "blind pairs");
let stopped = false;
async function work() {
  while (!stopped && tasks.length) {
    try { await tasks.shift()(); }
    catch (error) {
      stopped = true;
      console.error("Review failed", error?.status ?? "unknown");
      process.exitCode = 1;
    }
  }
}
await Promise.all([work(), work(), work()]);
