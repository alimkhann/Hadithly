# Split quality evidence

The existing `scripts/local-ci.py --pr NUMBER` path still owns the normal required
GitHub status. The optional split verifier currently has **no approved configuration
pins** and cannot publish a status. Smoke, targeted iOS, screenshots, and unverified
provider results are supplemental evidence only.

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
normalized compiled SHA-256, per-group proof-command SHA-256 and expected binding
count in `SPLIT_APPROVED_CONFIG` on trusted main. Review those digests against the
complete approved provider-compiled graph and actual step readback before
pinning: `split_compiled_digest` replaces only the exact PR/head/base environment
assignment values, preserving the surrounding bytes. Pin exactly three bindings
per key if the provider prunes inactive modes, or five if the reviewed compiled
graph retains the two existing inactive job definitions. Do not pin
an arbitrary run's digest, accept dynamic setup configurations, or weaken a
failed comparison to make the first run pass. The [CircleCI v2 API](https://circleci.com/docs/api/v2/)
supplies the configuration, pipeline values, workflow and individual job details.
The [CircleCI v3 job endpoint](https://circleci.com/docs/api/v3) independently
confirms a single normal execution, the exact approved named proof command and exit
code, and absence of interactive/SSH, additional command, or rerun steps. Record
and review those actual provider response fields before approving any pins.

## Running the controller after approval

Use a fresh, trusted, current-main checkout with no untrusted ignored files,
local Git configuration, or Python startup overrides and the exact PR commit fetched but
**not checked out**. Load a dedicated CircleCI Read-scope personal token only in
the local controller process; avoid putting the token in a command line, source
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
