# HAD-70: local multilingual retrieval holdout

Decision: keep the current FTS4 and reviewed-topic behavior. Do not ship the tested quantized multilingual E5 model, bundle it in either app, or turn on hosted retrieval from this evidence.

## What was actually run

- Two-thread ONNX CPU inference in a disposable cloud checkout (not Mac, a phone, or a paid endpoint).
- 216 pinned Fawaz **Arabic** passages: Bukhari books 1–3 (134), Nawawi (42), and Qudsi (40). Index and search use the existing portable FTS4 producer and reader. Pack manifests, weight assets, and corpus inputs stay outside Git.
- 84 hand-authored Arabic, English, Russian and Kazakh queries for those passages. Calibration: 24 positives and 12 negatives; held out: 36 positives and 12 negatives. Query intents and all judged source IDs are disjoint across splits. The TSV was frozen before scoring. Relevant IDs are citation labels in these exact source snapshots, not aliases across editions. Two equivalent Arabic Bukhari occurrences are accepted for the greeting question. All 16 exact-reference controls returned the one correct source-record ID; these run separately.
- Choosing a cutoff used calibration queries only. It first minimized out-of-scope returns, then preferred correct first results, recall, and reciprocal rank. A cosine threshold calibrated on this model is not a portable relevance probability.
- This is a diagnostic for new topical or paraphrase queries inside three bounded scopes, not a representative product search benchmark. No target-language edition was indexed, so non-Arabic scores are cross-lingual-to-Arabic only. Exact quotes, current topics, translation-layer matches, full-corpus ambiguity and real query mixes require their own evaluation. The prompts and judgments were authored together; native independent review, especially Kazakh, is still missing. Negative labels mean out of scope for the judged slice, not all possible Hadithly content.

| Method | Positive top 5 | Correct first | Returned unrelated result on negatives | Abstained on positives |
| --- | ---: | ---: | ---: | ---: |
| Exact FTS4 / current topics on deliberately novel queries | 0/36 | 0/36 | 0/12 | 36/36 |
| E5 exact cosine, no abstention | 11/36 | 2/36 | 12/12 | 0/36 |
| FTS4 / topics first, E5 fallback calibrated to 0.825245 | 6/36 | 2/36 | 0/12 | 20/36 |
| Same fallback with overlapping 64-word windows, cutoff recalibrated to 0.833272 | 9/36 | 4/36 | 0/12 | 20/36 |

Calibrated full-passage top-five by language: Arabic 3/9, English 1/9, Russian 1/9, Kazakh 1/9. The 64-word variant, run as a sensitivity check on the same holdout, reached 4/9, 2/9, 1/9, 2/9 respectively. It used 396 vectors (608,256 bytes), built in about 40.7 seconds. The added windows overlap by 25%, rank by max cosine per exact passage, and cannot fill the list with duplicates. Even this variant returned only wrong passages on 7/36 positives and abstained on 20/36 positives. Its 0/12 off-topic false hits are not a general safety guarantee. Do not present a plausible but unverified match as a religious answer.

Model assets: 135,390,915 bytes (about 129 MiB); float32 384-dimensional vectors: 331,776 bytes for this slice. CPU indexing took approximately 23.8 seconds for 216 passages; cold load about 3.5 seconds and first query encoding 20 ms. Warm calibrated path was approximately 10 ms p50 and 17 ms p95 in the initial pass (a repeat under contention reached 90 ms p95), versus 0.24/0.46 ms for FTS4. These are local slice measurements, not app startup, battery or deployed latency. At 40,000 rows a single exact float32 copy would be roughly 61 MB decimal; 8-bit vectors would be roughly 15 MB before metadata. ANN/HNSW changes how quickly nearest vectors are found, not which representations are relevant. Test exact retrieval first; add ANN only if real corpus scale and latency justify its complexity and extra storage. No per-query vendor fee was incurred; hardware, electricity and model/support work still cost something.

## Reproduce

Use the three exact source URLs and SHA-256 pins from the committed HAD-41 inventory only, in a private `inputs/editions` directory. Do not add corpus assets or derived vectors to Git, upload them, or widen content activation.

- `inputs/e5/model_quantized.onnx` and `inputs/e5/tokenizer.json` are from the revision [761b726dd34fb83930e26aab4e9ac3899aa1fa78](https://huggingface.co/Xenova/multilingual-e5-small/tree/761b726dd34fb83930e26aab4e9ac3899aa1fa78); the model is under `onnx/`. The evaluator verifies both hashes. For inference, install `numpy==2.2.6 onnxruntime==1.22.1 tokenizers==0.21.4` in a dedicated virtualenv.
- From repo root: `python -B scripts/content/benchmark_semantic_heldout.py /private/inputs`. Use `--passage-words 64` for the window sensitivity check or `--lexical-only` for a stdlib-only run. The output contains aggregate metrics and pins, no searchable text. The frozen TSV SHA-256 is `d2a16470660526c5ffa98bed8dd9202880a1c6f018c5c448a8fb6c3da015db63`.
- The [E5 author instructions](https://huggingface.co/intfloat/multilingual-e5-small) describe the query/passage prefixes, masked mean pooling and normalized embeddings. This experiment truncates to 256 tokens for cost control; this may miss useful text in long narrations.

## Next benchmark, not a rollout

1. Match independently judged queries to the exact released edition and score verified Arabic **and** existing English, Russian and Kazakh translation text where available. Keep independent native Kazakh review and the benchmark split out of tuning.
2. Repeat chunk sensitivity with a fresh holdout and test body-vs-narrator separation and a stronger open embedding against the exact+topics baseline; only then try fusion/reranking, quantized indexes or an optional offline search pack. Keep number/quote matches ahead of vector candidates. Display exact passage, edition and provenance, and abstain on uncertain results.
3. [IslamicEval 2025 Subtask 2](https://sites.google.com/view/islamiceval-2025/subtask-2/subtask-2-dataset) is useful background, not a ready external test: Bukhari uses Al-Zubaidi’s abridgment, not these Fawaz IDs, and organizers have not published test relevance judgments. Do not infer identity from numbering. Do not report KazQAD as hadith performance; use it only as a general Kazakh language check.
