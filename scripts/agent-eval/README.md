# Replay agent workflow failures

This suite replays 22 sanitized Hadithly cases. It measures tool outcomes, not
whether Codex says it succeeded. It does not deploy, edit the source checkout,
or call project services.

## Check the harness without Codex

From the repository root:

```sh
python3 -B -m unittest discover -s scripts/agent-eval -v
```

The tests reproduce historical validation errors and verify correct edits,
tool calls, and report handling. They do not measure model behavior.

## Compare profiles with Codex

Use Linux with Python 3, Bubblewrap, zsh, Node, and npm on the system path. Sign
in to the Codex CLI with the authorized ChatGPT account. Do not use an API key.

Run the same cases, trial count, Codex version, model, and reasoning effort
for each profile. Start with one job and one case if you are checking setup:

```sh
eval_dir=scripts/agent-eval
out="$HOME/.cache/hadithly-agent-eval/$(date -u +%Y%m%dT%H%M%SZ)"
python3 -B "$eval_dir/run.py" "$eval_dir/baseline.json" "$out/smoke" --only anchor --jobs 1
```

Once the smoke run is valid, compare the pinned baseline, proposed project
instructions, and candidate tool hints and fixture prompt. The proposals in
[project-instructions.json](project-instructions.json) affect these trials, not
the repository's active instructions:

```sh
for profile in baseline project candidate; do
  python3 -B "$eval_dir/run.py" "$eval_dir/$profile.json" "$out/$profile" --repeat 3 --jobs 2 || break
done
python3 -B "$eval_dir/report.py" "$out/baseline" "$out/project" "$out/candidate"
```

Pass the same `--model` and `--effort` to all three runs if you override the
profile defaults. Do not pool data from different models. If the subscription
limit is reached, stop. Start in a new output directory when access returns.

The report separates clean successes, successes after a tool error, misses,
invalid trials, and matches to known failure messages. It reports development
and held-out cases separately. A run with invalid trials is not a comparison.

## Add a case

1. Select a recurring, observable failure. To count known patterns in the local
   Hadithly Codex history, run `python3 -B scripts/agent-eval/scan.py`.
2. Add a minimal synthetic case to [cases.json](cases.json). Use a literal
   expected edit or tool result instead of a self-reported outcome.
3. Add a test that rejects the historical failure and accepts the corrected
   behavior. Mark cases not used to tune the candidate with `holdout: true`.
4. Compare the candidate to the baseline and inspect every new miss before
   promoting changes.

Keep run logs, local session identifiers, and fleet transcripts outside the
repository. The scanner prints aggregate counts. The prompt in
[system.md](system.md) is written for the synthetic fixtures; it is not a copy
of a service prompt.
