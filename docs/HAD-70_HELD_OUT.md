# HAD-70 held-out retrieval v1

Keep semantic retrieval off. Neither model preserved the precision of
[installed search](HAD-70_DISCOVERY.md). Multilingual E5 found more targets,
but returned a passage for three claims the collection contradicts. The LaBSE
hybrid found one additional target and answered one English question incorrectly.
Adding English vectors doubled the vector bytes without improving either
hybrid's overall Recall@5.

## Evidence boundary

The [frozen questions](../testdata/nawawi-retrieval-v1.tsv) predate model
scoring. Two independent machine reviews checked the wording against the
Arabic passages. The questions are original, including Kazakh. Native language
review is outstanding. Treat this set as a regression test after this run.
Use new blind questions for future model selection.

There are 16 development cases and 34 test cases. Each language has five
positive test questions, one near miss, one absent answer and one contradictory
claim. A corrective passage may be useful for a contradiction, but it does
not support the claim. We count these separately. One valid and one missing
printed reference bypass ranking and must resolve exactly or abstain. They
are excluded from relevance metrics. Development and test targets are
disjoint. The six existing topic examples are excluded as targets.

The local QA run uses the HAD-41 Fawaz snapshot and the exact Arabic and
English Nawawi manifests from the HAD-78 reviewed membership inventory.
The [private evidence note](https://linear.app/hadithly/issue/HAD-70#comment-04cb31bd-6305-4ef3-bd35-fc8db20851c6)
identifies the retained inventory, its hash and both entries. The original
alignment file was unavailable.
The English reconstruction must reproduce the reviewed manifest digest,
including all 42 canonical mappings, before indexing. Each model gets a
fresh process. The in-memory keys bind manifest, canonical ID and text digest.
No passage, query history or vector database persists. This is a private replay
under the [corpus policy](evidence/HAD-57/README.md#development-and-release).
The hashes pin identity, not continuing permission. Stop on withdrawal and
rejudge all labels for a changed corpus. No distribution grant is inferred.

[IslamicEval](https://sites.google.com/view/islamiceval-2025/subtask-2/subtask-2-dataset)
uses a different Bukhari selection. No verified mapping and reuse approval for
that slice accompanied these editions. Its Quran judgments and no-answer labels
are excluded. [KazQAD](https://github.com/IS2AI/KazQAD) is a separate Wikipedia
task and contributes no hadith judgments.

## Method

Run the existing portable FTS4 phrase search, with the selected English pack
first when present, then Arabic. Test the shipped whole-query topic fallback
separately. Dense retrieval uses exact cosine over normalized vectors, taking
the best score per canonical ID across eligible packs. The 42 IDs need no
approximate search. Hybrid keeps lexical and topic hits and invokes calibrated
dense retrieval on a miss. No reranker runs.

Both encoders use the existing Arabic search normalization, one sequence at
a time, truncated at 512 tokens. [E5](https://huggingface.co/intfloat/multilingual-e5-small)
uses mean pooling with `query: ` and `passage: ` in every language.
[LaBSE](https://huggingface.co/sentence-transformers/LaBSE) uses CLS, its
trained dense projection and tanh. Accept only scores strictly above the
largest top score on the eight development negatives. E5 cutoffs were
0.803902 with Arabic and 0.819453 with both packs. LaBSE yielded 0.343551
for both. The runner uses unrounded scores. No threshold was tuned on test.

Precision is correct first results divided by answered queries. Recall and
MRR use the 20 positive questions. False hits count the 12 abstention cases.
All methods passed both printed reference controls.

| Packs | Method | Precision@1 | Recall@1 | Recall@5 | MRR@5 | False hits | Warm p50 / p95 ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Arabic | FTS4 | 1 | .05 | .05 | .05 | 0 | .04 / .07 |
| Arabic | Topics | 1 | .05 | .05 | .05 | 0 | .04 / .08 |
| Arabic | E5 raw | .188 | .30 | .40 | .327 | 12 | 5.81 / 8.81 |
| Arabic | E5 calibrated | .333 | .25 | .30 | .267 | 3 | 5.41 / 7.45 |
| Arabic | E5 hybrid | .333 | .25 | .30 | .267 | 3 | 5.82 / 9.22 |
| Arabic | LaBSE raw | .125 | .20 | .40 | .30 | 12 | 16.04 / 26.18 |
| Arabic | LaBSE calibrated | .50 | .05 | .05 | .05 | 0 | 16.63 / 22.96 |
| Arabic | LaBSE hybrid | .667 | .10 | .10 | .10 | 0 | 24.15 / 45.96 |
| Both | FTS4 | 1 | .05 | .05 | .05 | 0 | .18 / .62 |
| Both | Topics | 1 | .05 | .05 | .05 | 0 | .10 / .46 |
| Both | E5 raw | .219 | .35 | .65 | .454 | 12 | 8.69 / 14.76 |
| Both | E5 calibrated | .333 | .20 | .30 | .229 | 3 | 7.75 / 14.48 |
| Both | E5 hybrid | .333 | .20 | .30 | .229 | 3 | 10.60 / 18.62 |
| Both | LaBSE raw | .25 | .40 | .55 | .452 | 12 | 16.45 / 27.09 |
| Both | LaBSE calibrated | .50 | .05 | .05 | .05 | 0 | 17.66 / 30.37 |
| Both | LaBSE hybrid | .667 | .10 | .10 | .10 | 0 | 16.27 / 33.67 |

Each cell below gives correct first hits over answers, then targets found
in the first five out of five. A dash means no answers. E5 hybrid returned
one contradiction in each of Arabic, English and Kazakh, with either pack
selection. Neither hybrid answered a near miss or an absent question.

| Method | Arabic | English | Russian | Kazakh |
| --- | --- | --- | --- | --- |
| FTS4 or topics, either selection | 1/1, 1/5 | -, 0/5 | -, 0/5 | -, 0/5 |
| E5 hybrid, Arabic | 3/5, 3/5 | 0/3, 1/5 | 1/2, 1/5 | 1/5, 1/5 |
| E5 hybrid, both | 3/4, 3/5 | 0/4, 1/5 | -, 0/5 | 1/4, 2/5 |
| LaBSE hybrid, either selection | 1/1, 1/5 | 0/1, 0/5 | -, 0/5 | 1/1, 1/5 |

## Local cost

Linux ARM64 Docker on a shared Mac, two CPU limit, one inference thread.
Warm timings include lookup through ranked IDs over three repetitions of 34
queries including reference controls. Cold includes model verification, load,
vector build and first dense retrieval. FTS4 first open and lookup took
0.27 ms for Arabic and 1.86 ms paired in the E5 runs. The indexes used
65,536 and 73,728 bytes respectively for Arabic and English. Timing varies
with host load. No phone latency or hosted cost follows from this test.

| Model | Packs | Cold s | Build CPU s | Peak RSS MiB | Vector bytes | Unchanged / drop / restore one ms |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| E5 | Arabic | 3.04 | 1.48 | 692 | 64,512 | .27 / .21 / 31.53 |
| E5 | Both | 10.69 | 6.87 | 692 | 129,024 | 20.25 / 8.16 / 242.93 |
| LaBSE | Arabic | 8.10 | 4.65 | 1541 | 129,024 | 1.62 / .40 / 107.39 |
| LaBSE | Both | 22.68 | 12.70 | 1542 | 258,048 | 3.84 / 2.33 / 352.03 |

These are in-memory refresh probes. No-op and removal encoded zero rows.
Restoring the last row encoded one. The benchmark checks membership on each
refresh. No device indexing, model packaging, hosted calls or app changes.

## Replay

Use an empty private directory D. The following downloads public pinned files
only. Models and tokenizers total about 630 MiB. Run from the repository root.

```bash
set -eu
D=$(mktemp -d)
mkdir "$D/editions"
base=https://raw.githubusercontent.com/fawazahmed0/hadith-api/df57907be35291c91ad6a6691180e22ca9920784
for lang in ara eng; do
  file="editions/$lang-nawawi.min.json"
  curl -fsSL --max-time 60 "$base/$file" -o "$D/$file"
done
for name in multilingual-e5-small LaBSE; do
  rev=761b726dd34fb83930e26aab4e9ac3899aa1fa78
  if [ "$name" = LaBSE ]; then rev=147002d501fc76ecd313c631999ea796520fea74; fi
  mkdir "$D/$name"
  for file in tokenizer.json onnx/model_quantized.onnx; do
    curl -fsSL --max-time 480 --max-filesize 540000000 "https://huggingface.co/Xenova/$name/resolve/$rev/$file" -o "$D/$name/${file##*/}"
  done
done
curl -fsSL --max-time 60 https://huggingface.co/sentence-transformers/LaBSE/resolve/836121a0533e5664b21c7aacc5d22951f2b8b25b/2_Dense/model.safetensors -o "$D/LaBSE/model.safetensors"
docker run --rm -v "$D:/d" python:3.12-slim pip install --target /d/lib numpy==2.2.6 onnxruntime==1.22.1 tokenizers==0.21.4 safetensors==0.5.3
for model in multilingual-e5-small LaBSE; do
  for pack in '' --paired; do
    docker run --rm --network none --cpus=2 --memory=2500m --read-only --tmpfs /tmp:size=64m \
      -e OPENBLAS_NUM_THREADS=1 -e PYTHONPATH=/d/lib -v "$PWD:/repo:ro" -v "$D:/d:ro" -w /repo \
      python:3.12-slim timeout 180 python -Bu scripts/content/benchmark_held_out.py /d "$model" $pack
  done
done
```

For lexical-only replay on Linux, stop after fetching the editions and run
`python3 -B scripts/content/benchmark_held_out.py "$D" lexical --paired`.
The runner prints per-language scores for every method, per-query ranks
in test order without references, wall times, CPU time and peak memory.
