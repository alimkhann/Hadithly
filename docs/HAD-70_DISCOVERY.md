# HAD-70 local discovery

Installed Reader search tries one additional Arabic phrase when exact aliases and
ordinary text in both selected layers miss. Six topics cover intention, anger,
harm, the five pillars, speech and neighbors. The entire normalized query must
match a listed expression. This is bounded query expansion. It cannot interpret
arbitrary questions or establish equivalence between editions.

The additional lookup uses the same authorized Arabic FTS4 handle, limit,
canonical location, publisher, manifest digest and deadline. Reference-only
search bypasses it. The Reader checks access again on open. Existing installed
indexes rebuild only for missing, changed or damaged layers. No additional
passage index, query cache, telemetry, permission, download or provider call
is needed. Hosted and legacy indexes have no new search mode.

## Reproduce on Linux

Use Python 3.12 with SQLite FTS4. Work from the repository root with a private
scratch directory. The pinned Fawaz Arabic Nawawi edition is for local QA under
the [development policy](evidence/HAD-57/README.md#development-and-release).
The benchmark checks the HAD-41 archive digest before reading any passage.
The locally derived manifest has unverified distribution terms. It cannot be
published or installed through this script. Recheck eligibility before replay
and stop using the snapshot on withdrawal.

```sh
D=$(mktemp -d)
mkdir "$D/editions"
revision=df57907be35291c91ad6a6691180e22ca9920784
curl -fsSL "https://raw.githubusercontent.com/fawazahmed0/hadith-api/$revision/editions/ara-nawawi.min.json" -o "$D/editions/ara-nawawi.min.json"
python3 -B scripts/content/benchmark_discovery.py "$D" --lexical-only
model=https://huggingface.co/Xenova/paraphrase-multilingual-MiniLM-L12-v2/resolve/2c4055b12046f11709e9df2c122e59ffbdc2f900
curl -fsSL "$model/tokenizer.json" -o "$D/tokenizer.json"
curl -fsSL "$model/onnx/model_quantized.onnx" -o "$D/model_quantized.onnx"
python3 -m venv "$D/env"
"$D/env/bin/pip" install numpy==2.2.6 onnxruntime==1.22.1 tokenizers==0.21.4
"$D/env/bin/python" -B scripts/content/benchmark_discovery.py "$D"
```

The experiment builds the existing portable index over all 42 passages.
Each positive has one expected canonical ID in that edition. Two printed
references bypass embedding. Other queries cover Arabic with marks, inflections,
transliteration and English, Russian and Kazakh paraphrases targeting Arabic.
There are no translated packs in this run. Seven queries require abstention,
including two ambiguous terms. The topics and cases were developed together.
This measures known coverage, with no estimate of generalization.

MiniLM uses the first 128 tokens, mean pooling and cosine similarity. Hybrid
keeps lexical hits and uses dense retrieval on a miss. The threshold variant
rejects scores below 0.5. The ranks in the output follow positive case order.
Zero denotes a miss in the first five. Each row uses the same 32 queries and
three warm repetitions. Times are Linux ARM64 container observations in ms.

| Method | Recall@1 | Recall@5 | MRR@5 | False hits / 7 | Warm median | Warm p95 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| FTS4 | .20 | .20 | .20 | 0 | .018 | .044 |
| FTS4 with topics | .72 | .72 | .72 | 0 | .032 | .141 |
| MiniLM | .16 | .32 | .223 | 6 | 2.22 | 3.25 |
| Hybrid | .24 | .36 | .29 | 6 | 2.11 | 3.14 |
| Hybrid at 0.5 | .20 | .20 | .20 | 0 | 2.23 | 3.73 |

The portable index took 44 ms and 65,536 bytes. Its first lookup took
0.18 ms. Model load and first encoding took 1.52 s. Encoding the 42 passages
once took 1.50 s on one CPU thread and added 64,512 bytes of in-memory vectors
plus 135,391,039 bytes for weights and tokenizer. No vectors persist.
The experiment uses fixed public test queries and no network at runtime.
Hosted costs and device inference remain unmeasured.

Keep dense retrieval off. Its recall gain disappeared at the tested rejection
threshold. The topic fallback matched both references, all six Arabic cases,
three transliterations, four of seven English queries and three of four Russian
queries. All three Kazakh probes missed. Kazakh expansion, open-ended semantic
search and hosted indexing remain off. No translation or religious review is
implied.

## Exact Kazakh phrase follow-up

HAD-101 adds three exact Kazakh queries for intention, anger, and purity, plus
the equivalent English purity phrase. On the same pinned 42-passage Nawawi
benchmark, topic top-one recall rose from 18/25 to 22/25. The three known Kazakh
probes went from 0/3 to 3/3, with no false hits on the same seven abstentions.
These are known-query checks, not generalization or a language review. Exact
and lexical results still take priority; no model, hosted lookup, or new corpus
ships.
