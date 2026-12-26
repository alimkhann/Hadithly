# Split quality evidence

The existing `scripts/local-ci.py --pr NUMBER` path still owns the normal required
GitHub status. The optional split verifier is pinned to one independently reviewed
immutable configuration and only publishes the same status after all three exact
quality receipts are authenticated. Smoke, targeted iOS, screenshots, and
unverified provider results are supplemental evidence only.

## Approval and trust boundary

Use one independently reviewed immutable source at
`.circleci/config.yml` on the dedicated CircleCI proof branch. Its manual
`hadithly_split_proof` workflow must run exactly `proof_shared`, `proof_android`
and `proof_ios`, three real build jobs. They must run the same stock quality groups
and workflow checks the single-host gate requires. Do not run real Android jobs
or accept SDK licenses without the owner's separate authorization. Workers must
not receive GitHub write credentials, a CircleCI read token, or production secrets,
and must not publish the protected status.

After the independent review and authenticated provider readback, pin the exact
split pipeline definition UUID, immutable config commit, source SHA-256,
normalized compiled graph SHA-256, per-group proof-command SHA-256 and expected
binding count in `SPLIT_APPROVED_CONFIG` on trusted main. Review all digests against
the complete approved source and provider-compiled graph. The observed compiler
prunes inactive modes and emits exactly the three split job definitions, each
environment as a list of single-key mappings. The verifier rejects duplicates,
unapproved job/step/workflow shapes, and incorrect group/mode/license settings.
It normalizes only the three exact PR/head/base bindings per key, retains every
other graph field, and represents each complete command by its SHA-256 and byte
length. The canonical JSON digest must match the independently derived source
graph. Compiled source commands must also derive the pinned executed-command
digests using the provider's observed Linux and macOS default Bash shebangs.
Do not pin an arbitrary run's digest or accept dynamic setup configuration.

The [CircleCI v2 API](https://circleci.com/docs/api/v2/) supplies configuration,
pipeline values, workflow and individual job metadata. The v2 response may omit
trigger parameter metadata; the immutable source, exact active compiled graph
and exact three environment bindings still establish the approved PR/head/base.
Any supplied trigger parameters must agree. V2 collection cursors are not
inferred when omitted; the v3 workflow-ID-filtered Jobs API documents a complete
unpaged job list, and the v3 run search gives explicit uncapped nested workflow
and job counts with `is_truncated: false`. The controller corroborates the exact
v2 IDs, timestamps and outcomes against both independent v3 collection views.
Only the documented read-only `POST /api/v3/runs/search` is used, scoped to the
same project, pipeline number and two-minute run creation window; no trigger
or update endpoints are allowed. The exact one complete workflow and three
distinct build jobs establish that no approval job exists. If a separate
pending-approvals collection is present, it must explicitly contain zero.
See the [CircleCI v3 API](https://circleci.com/docs/api/v3/index.html).

The v3 job detail also confirms the exact executor, one normal execution, two
named provider initialization steps without commands, and the exact approved
named proof command with exit zero. Additional steps, SSH or reruns, unexplained
configuration, missing counts, and mismatched identity or timestamps all fail
closed. Record and review the actual provider response before approving pins.

The initial provider calibration was [run 8](https://app.circleci.com/pipelines/github/alimkhann/Hadithly/8/workflows/fbfa521a-9702-403b-98e7-03debce86805).
Its authenticated full graph was one nontruncated workflow and three
nontruncated build jobs, all successful. The normalized compiler digests
matched the immutable reviewed source, and the job detail commands matched
the independently derived Bash-wrapped commands. The calibration ran against
its then-current base and is not reusable to approve a PR against a later
main commit.

## Running the controller after approval

Use a fresh, trusted, current-main checkout with no untrusted ignored files,
local Git configuration, or Python startup overrides and the exact PR commit fetched but
**not checked out**. Use a trusted Python interpreter that already has PyYAML
installed to parse the provider-compiled YAML; the stock path needs no new
dependency. Load a dedicated CircleCI Read-scope personal token only in the local controller process; avoid putting the token in a command line, source
file, GitHub environment, or CircleCI job. Example for Bash:

```bash
read -r -s -p 'CircleCI read token: ' circle_read_token; printf '\n'
HADITHLY_CIRCLECI_READ_TOKEN="$circle_read_token" \
  python3 -E -B scripts/local-ci.py --pr NUMBER --split-pipeline PIPELINE_UUID
unset circle_read_token
```

The controller accepts only an all-scope PR with unchanged gate code/configuration
and test/build entry manifests (including package scripts, Gradle, Xcode schemes and
project config). Review the exact candidate diff independently before launch: no CI
gate can by itself prove candidate tests are meaningful.
It checks exact same-repository live branch identity, current main ancestry,
commit attribution, whitespace, added Markdown links, dependency lock and strict
branch protection. A fresh authenticated provider read must then bind the exact
PR/head/base to the approved configuration and all three distinct successful build
jobs, including their individual project/pipeline/workflow IDs. It rechecks live
branch protection and both Git refs immediately before publishing the existing
required status. An incomplete, stale, duplicate, failed or unapproved proof emits
no status. Use the stock local gate for narrower scopes or changes to gate code;
do not publish a substitute success or merge based on a partial provider run.
