# Private Nawawi topic search

The topic caption and matching path is disabled without an explicitly enabled,
authorized private Debug catalog. In an isolated QA build, typing an exact topic
label in Reader search and opening its result exposes the same AI caption in the
source sheet above the assessments. Ordinary text results take precedence.
Topic search uses the current Arabic index with or without an installed
translation. Expiry, denial and withdrawal use the existing Reader checks.
There is no inference during browsing, downloading or searching.

## Scope and rights

The [operator tool](../backend/tools/topics/classify.py) checks the active
owner-local Convex search grant for the pinned Arabic edition and the
SHA-256 of its 42-record pack. It verifies the ordered source numbers,
then maps each record to an [existing English discovery title](../testdata/nawawi-discovery.json).
Only that title enters the model state. No publisher passages, translations,
grades, source identifiers or user activity go to inference. This approach
can miss subjects omitted by the titles.

The diagnostic catalog contains localized labels, scored IDs and version
metadata but the classifier always exports `presentationEnabled: false`.
Native clients also reject a missing enablement flag. The current evaluated
catalog is held; do not copy or edit it to enable presentation.
Keep the populated catalog private. The public repository contains only
synthetic unit-test fixtures and classifier code. An explicitly approved local QA fixture can be staged at
`catalog/private/reading-topics.json` (ignored by Git). Only Debug builds
include it; iOS removes any stale copy when building Release or TestFlightBeta.
Public use and other
editions remain subject to [rights review](OPEN_GATES.md#corpus-rights-review).
A different Arabic manifest cannot use these assignments.

## Reproduce

Use the pinned reference labels in the ignored
`backend/tools/topics/.private/gold.json` (digest checked by the evaluator).
The reference and model catalog do not belong in the public repository.
Use the isolated loopback registry and verified Nawawi artifacts from the
[private search replay](evidence/HAD-70/README.md). Run the
[jevos-v4 release](https://github.com/feder-cr/jev/releases/tag/jevos-v4)
with its OpenVINO INT8 archive on loopback port 8017 after verifying the
release checksums. Keep the run directory outside the checkout.

```sh
D=$(mktemp -d)
python3 -B -m unittest discover -s backend/tools/topics
for batch in 1 2 3 4 5 6 7 8 9 10 11
do
  python3 -B backend/tools/topics/classify.py "$D/run.json" --max-attempts 42 --batch 4 || break
done
python3 -B backend/tools/topics/classify.py "$D/run.json" --max-attempts 0 --export "$D/reading-topics.json"
```

One request asks nine independent yes/no questions. Each batch allows
one to eight requests. The checkpoint locks out concurrent writers, records
each attempt before dispatch and retains completed scores, including empty
classifications. Stop with Ctrl-C or SIGTERM. Reuse the same path to resume.
An interrupted call counts against the cumulative attempt limit. Increasing
the limit permits explicit retries up to 50 attempts. Use a separate checkpoint
for each changed profile. Recheck the grant on export. Evaluation is not publication. The generated hold remains inert even if
staged; use a separately authorized review decision before permitting real
classifications. No enabled real catalog is currently approved. Do not commit
the populated output.

TypeSafe's [Jev 1.16.0](https://typesafe.ai/blog/jev-1-16) uses the same
[System One contract](https://api.typesafe.ai/docs) at a fixed HTTPS endpoint.
It requires a separate approved budget, an operator-only JEV_API_KEY and both
`--model jev-1.16.0` and `--allow-billable-jev`. The attempt cap counts
requests, not dollars. No automatic provider fallback is configured.


## Initial owner-local evaluation

The same 42 pinned English discovery titles were classified locally using
JevOS v4 (OpenVINO INT8). The evaluation contains 378 decisions, 31 reference
positive tags and 21 hard negatives. Its reference was frozen before the model
run; no human review or new source language was evaluated. The two checkpoint
files contain identical scores, not independent model evaluations.

| Policy | Correct / shown | Covered rows | Recall | False tags |
| --- | ---: | ---: | ---: | ---: |
| Exact title keywords alone | 17 / 17 | 13 / 42 | 17 / 31 | 0 |
| Frozen blind policy (0.95 + keyword confirmation) | 4 / 4 | 4 / 42 | 4 / 31 | 0 |
| Inspected 0.90 model only | 14 / 15 | 12 / 42 | 14 / 31 | 1 |
| Inspected 0.90 + keyword confirmation | 13 / 13 | 10 / 42 | 13 / 31 | 0 |

The adjusted policy is diagnostic on the already inspected sample, not a new
blind score. The model adds no demonstrated benefit over title keywords on
this set, and a full hadith-body classification was not attempted. The
owner-local catalog is a narrow reproducible trial, not a recommendation to
activate or expose these assignments publicly. For broader classification,
freeze additional authorized source text and independent labels before
changing the questions or thresholds. Keep title-only and source-text runs
separate, and compare both against a non-model baseline.

The checkpoint reports 42 requests and 6,773 input tokens per run; both
checkpoints were served by the local CPU engine (zero paid provider calls).
The original artifacts and logs remain outside the repository.

## Independent synthetic challenge (December 24)

An independent agent froze 30 original synthetic titles (15 positive tag
judgments and 18 negative titles) before running the existing local model. They
are not publisher text or actual hadith classifications. The same prompts and
0.90 threshold were used, with no downloads or provider calls. The run took
11.194 seconds; there was no native-device timing.

| Policy | Correct / shown | Precision | Recall | Hard-negative false tags |
| --- | ---: | ---: | ---: | ---: |
| Exact title keywords | 8 / 25 | 32% | 8 / 15 | 17 |
| Model only | 12 / 15 | 80% | 12 / 15 | 3 |
| Model and keyword confirmation | 7 / 10 | 70% | 7 / 15 | 3 |

The historical score receipt does not itself bind questions and threshold.
Its replay must use `--allow-historical-unbound` explicitly and cannot count
as a profile-bound replay. New receipts bind both fields.
All arms fail the required 95% precision and zero serious false-tag threshold.
In particular the model incorrectly tagged fasting in three explicitly
out-of-topic titles. The earlier 13/13 observed precision on the inspected
Nawawi set cannot override this independent failure. No current model-generated
topics are enabled. To reproduce the challenge without a hosted provider:

```sh
python3 -B backend/tools/topics/benchmark_independent.py "$D/challenge-receipt.json" --run-local
python3 -B backend/tools/topics/benchmark_independent.py "$D/challenge-receipt.json"
```

The branch does not claim permission to send publisher text to another model.
The exact local reading grant verifies the text can be read in the isolated
owner catalog; it does not independently prove third-party AI processing or
redistribution rights for every edition. Existing verified installed
HadeethEnc publisher categories remain available through the Library's
publisher-topic path where access and locale match, without inference.

## Local native QA

The ordinary native unit fixture uses synthetic metadata and verifies the
digest, canonical ID, held/missing enablement, and exact localized topic
matching. The opt-in native integration tests exercise the authorized existing
Nawawi test collection, without relying on real-model output. In that isolated
test workspace only, the following stages one independently specified QA tag on
the exact current #16 passage using the existing pinned grant. It is a test
fixture, not a model result or a release catalog.

```sh
PYTHONPATH=backend/tools/topics python3 -B - <<'PYTHON'
import json
from pathlib import Path
from classify import MANIFEST, passages

source = json.loads(Path("testdata/reading-topics-fixture.json").read_text())
source["manifestSHA256"] = MANIFEST
source["entries"][0]["canonicalId"] = passages()[15]
target = Path("catalog/private/reading-topics.json")
target.parent.mkdir(exist_ok=True)
with target.open("x") as file:
    json.dump(source, file)
PYTHON
```

On iOS, set `HAD72_TOPICS=1` and (for the UI case) `HAD45_CONTENT_PILOT=1`
as runner environment variables and select
`LayeredSearchTests/testNawawiTopicTracksInstalledAccess`,
`LayeredSearchTests/testTopicCatalogRequiresExactSourceAndPassage` and
`DevelopmentContentUITests/testTopicOpensNawawi`. On the verified Android
emulator with the matching Debug backend and reversed loopback ports, opt in:

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 --had72-topics \
  --class com.hadithly.app.LayeredSearchAcceptanceTest#nawawiTopicTracksInstalledAccess \
  --class com.hadithly.app.DevelopmentContentJourneyTest#topicOpensNawawiWithoutSubmitting
```

The Android private cases require the explicit instrumentation argument as well
as the isolated URL. When an authorized owner-only meaning beta is available
and its budget permits a combined check, include the existing Nawawi and Samt
meaning routes with the topic fixture still staged. Set `HAD70_MEANING=1` and
`HAD70_MALIK=1` for the two iOS UI cases, and add
`DevelopmentContentJourneyTest#submittedMeaningOpensNawawi` and
`DevelopmentContentJourneyTest#submittedMeaningOpensSamtSecondVolume` to
the Android selection. A submitted Nawawi result must carry the exact
synthetic caption; the different Samt manifest must not. The unsubmitted
topic test must not produce a meaning result. Debug packaging stages only the exact private
`reading-topics.json` file; other contents of that directory never enter
resources. Remove the QA fixture after the run and leave all generated real
catalogs held.
