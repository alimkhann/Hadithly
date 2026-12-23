"use node";
import { GoogleGenAI, Type } from "@google/genai";
import { GENERATION_MODEL, GENERATION_PROVIDER_SETTINGS, PROVIDER_TIMEOUT_MS } from "../lib/generationPolicy";

export function requestGeminiTranslation(apiKey: string, prompt: string[]) {
  const ai = new GoogleGenAI({ apiKey });
  return ai.models.generateContent({
    model: GENERATION_MODEL,
    contents: prompt.join("\n"),
    config: translationConfig(),
  });
}

export function translationConfig() {
  const { temperature, maxOutputTokens, thinkingBudget } = GENERATION_PROVIDER_SETTINGS;
  return { temperature, maxOutputTokens, responseMimeType: "application/json",
    abortSignal: AbortSignal.timeout(PROVIDER_TIMEOUT_MS),
    httpOptions: { timeout: PROVIDER_TIMEOUT_MS, retryOptions: { attempts: 1 } },
    thinkingConfig: { thinkingBudget },
    responseSchema: { type: Type.OBJECT, properties: {
      translation: { type: Type.STRING }, confidence: { type: Type.NUMBER },
      riskFlags: { type: Type.ARRAY, items: { type: Type.STRING } }, glossaryNotes: { type: Type.ARRAY, items: { type: Type.STRING } },
      usedReferenceIds: { type: Type.ARRAY, items: { type: Type.STRING } },
    }, required: ["translation", "confidence", "riskFlags", "glossaryNotes", "usedReferenceIds"] },
  };
}
