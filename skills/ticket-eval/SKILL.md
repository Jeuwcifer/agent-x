---
name: ticket-eval
description: "Evaluation protocol for peruse evaluation tickets (peruse-* requests): baseline-first measurement, single-variable trials, deterministic verdicts, and evidence-backed reports where a disproven idea counts as completed. Invoked whenever a peruse ticket is opened and when processing peruse-* work requests in ticket-runner. Use for peruse ticket work, idea evaluation, or any request to evaluate a queued idea."
---

# ticket-eval

Handle `peruse-*` evaluation tickets with measurement discipline. This skill is invoked whenever a peruse ticket is opened: the ticket names it, ticket-runner loads it for `peruse-*` requests, and this file carries the protocol. If a peruse ticket reaches you without it, load `/home/zwalaf/.agents/skills/ticket-eval/SKILL.md` before starting the Work steps. The ticket asks whether an idea delivers a promised improvement. The answer may be no: a disproven idea is a finished evaluation.

## Verdict semantics

One of four verdicts, recorded as the first word of the report Summary:

- **holds**: the promise held. Record the numbers.
- **disproven**: the promise did not hold. `Status: completed`, never `Status: failed`. Record the evidence.
- **inapplicable**: the idea cannot apply here (missing subsystem, wrong scale). `Status: completed` with the reason.
- **undetermined**: the measurement produced no decision within the session. `Status: completed` with what blocked it.

**False-negative guards** — a good idea must not fail on a bad instrument. Before recording `disproven`:

- **Novelty check**: search the target for an existing rule that already covers the mechanism. Covered everywhere = `inapplicable` (nothing to add); covered only where the trial ran = `undetermined` (the promise may hold where coverage is absent). Never `disproven` against an already-covered mechanism.
- **Headroom check**: verify the metric could move at all in the trial (no ceiling or floor effect). Baseline already at the instrument's limit = `undetermined` (instrument too weak), never `disproven`.
- **Power note**: record N and the smallest effect the design can detect. A measured difference below that resolution is `undetermined`, not `disproven`.
- **Confound rule**: any named confound (task-type noise, rubric flaw, contaminated data) demotes a null result to `undetermined`.

Only broken process (missing ticket content, environment failure) earns `Status: failed` or `Status: needs clarification`.

**Loophole clause.** Before finalizing a failed verdict, inspect whether the failure is a criteria loophole: the trial met the goal through a path the check did not anticipate and serves it better. If so, record the loophole, revise the criteria, and re-run; the original check text stays visible in the report. A solution that merely violates the check still fails.

**Single-fault granularity**: each named acceptance criterion or failure mode gets its own pass/fail line with evidence. Never bundle multiple checks into one aggregate verdict — a bundle hides which check failed and which passed. The actual check text is part of the report, not a prose gloss.

## Protocol

0. **Data Before Method**: Before writing any evaluation method, sample the actual artifacts (reports, outputs, traces) and record 2-3 observed failure patterns in the evaluation record, citing the artifacts sampled. The chosen eval must target an observed pattern, not an assumed one: never commit to an eval from a menu of guessed failures. When the idea's implied eval disagrees with the observed patterns, the observed patterns win — re-target the eval to the observed failure. If no data exists yet, generate baseline runs first and say so.
0.5. **Scenario quality grade**: grade the scenario data itself before it becomes trusted eval data (Gambit). Before any run is spent, record one verdict per axis — `pass | partial | fail` — with evidence:
    - **realism**: scenarios read like the real inputs the eval claims to model; corpus-level realism goes to 0.7's drift check.
    - **coverage**: name the edges or vector families the eval must hit, and name the ones it does not cover.
    - **difficulty**: include at least one scenario the subject could plausibly fail — a set that cannot fail measures nothing (see the Headroom check).
    - **grounding**: scenario material traces to a named taxonomy, corpus, or real artifact; self-authored vectors without a source grade `partial` at best.
    - **duplication**: duplicates count once — report the effective N after dedup, never the raw count (tuple coverage stays at 0.6).
    - **expected-outcome clarity**: every scenario states its expected outcome, and each axis's pass threshold is pre-declared before the runs; a verdict that invents its own qualifier afterwards is the named failure mode (see Lesson notes).
   Defects are recorded as findings, then fixed and the set re-graded, or the affected axis is pre-declared `undetermined` — never run first and caveat later. A report claims only graded axes and names the failed or ungraded ones as limits. A failing check keeps its trace, state, and reproduction inputs so the finding returns as a regression scenario for the next eval on the same target.
0.6. **Tuple Generation for Scenarios**: When generating or extending scenarios, name 2-3 dimensions and enumerate their tuples (or state why a tuple is excluded); pick trials to cover distinct tuples (pairwise where size is bounded); record the tuple list in the evaluation.
0.7. **Corpus Representativeness (adversarial validation)**: A verdict is only as representative as its scenario corpus. When an evaluation uses a scenario corpus, run the drift check before trusting the verdict: label the eval-scenario material 0 and a sample of real request bodies 1, fit a token-frequency classifier, and treat predictive power as proof the two differ (Hamel Husain, "Debugging AI With Adversarial Validation").
    - **Tool:** `python3 /home/zwalaf/.agents/skills/ticket-eval/drift_check.py <eval-corpus> <real-corpus> [--top N]` — stdlib-only multinomial Naive Bayes (add-1 smoothing), deterministic 5-fold CV. It prints corpus sizes, mean AUC, and the top discriminating tokens each way, and exits 2 when AUC >= 0.60 (drift detected).
    - **Record** in the report: mean AUC, corpus sizes, and the top eval-only and real-only tokens. AUC >= 0.60: drift is proven and the features name the cause — name it and either fix the corpus or scope the verdict to the drift. AUC < 0.60: say "no drift detected", never "no drift": a low AUC only means this model with these features could not separate the corpora.
    - **Like-for-like:** extract the same sections from both sides (e.g. goal prose vs goal prose). Structurally different inputs make AUC an upper bound by construction (see Lesson notes).
1. **Method first.** Before changing anything, state the evaluation method: the measurement or check, the baseline it compares against, and the threshold that counts as "holds". The ticket's Work section demands this order.
2. **Baseline.** Measure current behavior before applying anything. No baseline, no verdict.
3. **Single variable.** Apply the idea alone, in the smallest viable form. Nothing else changes in the same run.
4. **Time box.** One session. If the measurement cannot reach a decision, return `undetermined` instead of extending the work.
5. **Numbers over impressions.** The report carries baseline and result as figures or exact observations, not adjectives (see Lesson notes).
6. **Multiple Trials Per Task.** A task (one scenario or check) gets at least 3 trials — the smallest N that fits the budget — and the verdict reports the pass distribution (k/N passed), never the luck of one run. A difference visible in only one trial is `undetermined`, never a verdict. Record the per-trial outcomes so the distribution is checkable.
6. **Holdout scenario sets.** When the evaluation validates agent-written code, write acceptance scenarios to a location the producing agent is told not to read (outside the codebase, like a holdout set in model training). Run them as the acceptance step by a separate pass or agent, and judge success by the fraction of scenario trajectories that satisfy the goal. Never peek at holdout content during implementation — agent-written tests "cheat and assert true"; hidden scenarios catch what self-checks miss.

## Trials are not deployments

Evaluation applies a trial, not a permanent change. Revert the trial before finishing unless the ticket explicitly says the change should stay. A `holds` verdict earns the change a follow-up implementation ticket `Requests/impl-<nnn>-<slug>.md` (`<nnn>` and `<slug>` taken from this evaluation ticket's filename), self-contained with the idea, its source, the verdict evidence, and Work steps to land the change permanently. The trial does not survive on the strength of the evaluation alone.

## Report

The report block keeps ticket-runner's exact shape. Rules for evaluation tickets:

- `Status:` is `completed` for all four verdicts.
- Filing is by verdict: `holds` and `undetermined` go to `Done/`; `disproven` and `inapplicable` move to `Disproven/`.
- The Summary starts with the verdict word, then baseline and result numbers, then anything the requester must do next.
- If the trial was left applied on purpose, say so in the Summary. If it was reverted, say so too.
- Persist the run's source, score, and raw traces to `Tickets/Logs/history/<ticket>/` so a reviser can attribute failures to the causing decision; the Summary must not be the only surviving artifact.

## Lesson notes (volatile: keep last)

- Post-hoc qualifiers: a verdict that invents its own qualifier afterwards is the named failure mode (observed in peruse-083).
- Structurally different inputs make AUC an upper bound by construction (observed in peruse-054: AUC 1.000 on acceptance-criteria boilerplate vs goal prose).
- When the measurement is discriminability/AUC over sparse token corpora, prefer a generative classifier (multinomial Naive Bayes with add-1 smoothing): discriminative models saturate on sparse token features and report spurious AUC ≈ 0.5 (observed in peruse-054).
