import { GoogleGenAI, ThinkingLevel } from "@google/genai";
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync, existsSync, mkdirSync } from "node:fs";
import { join } from "node:path";
import { requestGeminiTranslation, translationConfig } from "../convex/actions/translationProvider";
import { GENERATION_MODEL, generationUsage, tokenCostMicroUsd } from "../convex/lib/generationPolicy";
import { untrustedProviderDataBlock } from "../convex/lib/grounding";
import { groundedPrompt, readerPrompt } from "../convex/lib/readerPrompt";
import { readerTranslation } from "../convex/lib/translationSafety";

const digest = (text: string) => createHash("sha256").update(text).digest("hex");
const [directory, split, ...locales] = process.argv.slice(2);
const frozen = readFileSync(join(directory, "freeze.json"), "utf8");
if (digest(frozen) !== "7d081eaab0f328b268a5929ae8bcd397e9679520c63949e3e53e3efa772ec014" ||
  GENERATION_MODEL !== "gemini-2.5-flash-lite" || !["dev", "holdout"].includes(split)) throw Error("Unexpected benchmark");
const { groups, targets } = JSON.parse(frozen);
const folder = join(directory, split);
mkdirSync(folder, { recursive: true, mode: 0o700 });
const key = readFileSync(0, "utf8").trim();
if (!key || process.env.CONVEX_DEPLOYMENT !== "dev:festive-cobra-664") throw Error("Development only");
const model = process.env.BENCHMARK_MODEL ?? GENERATION_MODEL;
const pro = model === "gemini-3.1-pro-preview";
const stronger = model !== GENERATION_MODEL;
if (stronger && model !== "gemini-3.5-flash-lite" && !pro) throw Error("Unknown model");
if (pro && (split !== "dev" || locales.length > 3)) throw Error("Pro is limited to development");
let remainingMicroUsd = 1_000_000;
const tasks = [];
for (const locale of locales) {
  if (!targets.includes(locale)) throw Error("Unknown target");
  for (const id of Object.keys(groups)) {
    if (groups[id].split !== split) continue;
    for (const kind of ["hadith", "explanation"] as const) {
      const original = groups[id][kind];
      const block = untrustedProviderDataBlock({ arabicText: original, referenceDisplay: "" });
      const baseline = readerPrompt(locale, block);
      if (kind === "explanation") baseline[0] = baseline[0].replace("this hadith", "this existing publisher explanation");
      const arms = [baseline, groundedPrompt(locale, block, kind)];
      for (const arm of [Number(id) % 2, 1 - Number(id) % 2]) {
        if (stronger && arm === 0) continue;
        const path = join(folder, [id, locale, kind, arm, "json"].join("."));
        const prompt = arms[arm];
        const promptSHA256 = digest(prompt.join("\n"));
        if (existsSync(path)) {
          const prior = JSON.parse(readFileSync(path, "utf8"));
          if (prior.model !== model || prior.promptSHA256 !== promptSHA256) throw Error("Changed prompt");
          continue;
        }
        tasks.push(async () => {
          const reservation = pro ? 110_000 : stronger ? 25_000 : 20_000;
          if (remainingMicroUsd < reservation) throw Error("Batch budget reached");
          remainingMicroUsd -= reservation;
          const meta = { id, locale, kind, arm, promptSHA256, model };
          writeFileSync(path, JSON.stringify({ ...meta, state: "unknown" }), { flag: "wx", mode: 0o600 });
          const start = Date.now();
          try {
            const response = stronger ? await new GoogleGenAI({ apiKey: key }).models.generateContent({
              model, contents: prompt.join("\n"), config: {
                ...translationConfig(), thinkingConfig: { thinkingLevel: ThinkingLevel.LOW },
              },
            }) : await requestGeminiTranslation(key, prompt);
            const durationMs = Date.now() - start;
            const usage = generationUsage(response.usageMetadata);
            const accepted = readerTranslation(response, locale, original);
            const output = usage.outputTokens + usage.thinkingTokens;
            const microUsd = !usage.tokenUsageKnown ? null
              : pro ? usage.inputTokens * 2 + output * 12
              : stronger ? Math.ceil(usage.inputTokens * 0.3 + output * 2.5) : tokenCostMicroUsd(usage);
            if (microUsd === null) stopped = true;
            else remainingMicroUsd += reservation - microUsd;
            writeFileSync(path, JSON.stringify({ ...meta, durationMs, usage, raw: response.text, microUsd,
              state: accepted ? "candidate" : "held", modelVersion: response.modelVersion }));
          } catch (error) {
            console.error("Provider failure", error instanceof Error && "status" in error ? error.status : "unknown");
            stopped = true;
          }
        });
      }
    }
  }
}
let stopped = false;
if (tasks.length > 432) throw Error("Batch exceeds 432 requests");
async function work() {
  while (!stopped && tasks.length) await tasks.shift()!();
}
Promise.all([work(), work(), work()]).then(() => { if (stopped) process.exitCode = 1; });
