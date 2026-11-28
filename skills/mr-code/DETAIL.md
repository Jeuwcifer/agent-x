

# Disciplined Software Engineering

Apply these rules to all software design, implementation, testing, refactoring, code review, and version-control tasks across any programming language or runtime environment.

---

## 1. Core Engineering Mindset

0. **First Run the Tests**: When starting work on an existing project, run the test suite before making any changes. This discovers the test harness, gauges project size, and catches pre-existing breakage before new code compounds it. Projects without a test suite: record "no tests" and proceed.
0.5. **Identifier-First Exploration**: Work from lightweight identifiers (file paths, grep matches, function names) and load full content only on demand. Use grep/find to locate code; read only the specific sections needed. Load full files only when writing or editing them. Hybrid: a small stable brief up front, the rest explored at runtime.
0.6. **Phase-Scoped Action Gating**: Each work phase (diagnose, implement, validate, review, handoff) has its own allowed-action list. Keep a phase marker in your notes; attempts outside the current phase are refused with a note on what is allowed now. Violations are named in the report's evidence. Diagnose: read/grep only. Implement: edit code + run targeted tests. Validate: run full tests + typecheck, no edits. Review: read diff only, no edits. Handoff: write report + move files only.

1. **Tests Encode Requirements and Knowledge**:
   - Treat automated tests as executable specifications that encode domain knowledge and system requirements, not as an after-the-fact verification chore.
   - Use test creation as the first client of any unit under test to shape a clear, decoupled, and ergonomic public interface before implementation exists.
   - Apply test-driven discipline even to simple functions. Simple functions frequently accumulate complexity over time; starting without tests leaves future changes unprotected.
2. **Root-Cause Resolution Over Symptom Patching**:
   - When an error or defect points to a specific module as the origin, inspect that origin first to understand the root cause.
   - Fix defects at their source rather than adding defensive workarounds at call sites.
3. **Eliminate Surprise**:
   - Favor explicit control flow, explicit return values, and explicit state transitions over implicit language shortcuts that obscure side effects or return unintended values.
   - Design interfaces that are easy to use correctly and difficult to use in isolation by mistake.
   - During long tasks, every 3-5 significant steps (or after any step that changed nothing), ask one binary question: "Did this step move the goal?" A "no" requires naming the next concrete step or stopping the approach. One question, no rubric.
4. **Explore Unfamiliar Territory**:
   - When exploring unfamiliar territory or external integrations, use throwaway exploratory prototypes or isolated unit tests to discover constraints, then drive the real implementation through tests.
5. **Prototype Before Committing to Risky Choices**:
   - When a design or technology choice is risky (unfamiliar API, performance-critical path, two plausible architectures), spend one bounded throwaway prototype in /tmp comparing the chosen approach against its nearest alternative before implementing.
   - Record the comparison in the report, implement the winner, and never commit the prototypes. Routine changes skip the prototype.

---

## 2. Test-Driven Development (Red-Green-Refactor Protocol)

Every production behavior change or addition must follow a strict Red-Green-Refactor loop, one requirement at a time.

1. **Diagnosis Step (fixes of existing behavior)**:
   - Before writing the fix, state a structured diagnosis: the Symptom (the failing check and its message), the Cause (the mechanism that produces the symptom), and the Responsible Variable (the exact parameter, field, statement or line whose value or control flow is wrong).
   - Fix the responsible variable at its source. A change that suppresses the symptom while the cause remains is not a fix.
   - A defect found by probing, manual inspection, or logs — with no test catching it yet — is first captured as a failing test through public interfaces, then fixed. The test is the regression protection: re-break the fix once to prove the suite catches it.
   - During any debugging run past the first failed fix, maintain a `failed-approaches` ledger in the working notes or the ticket file — never only in conversation context, so it survives context resets: one line per attempt stating what was tried, why it failed, and the evidence. Check the ledger before each new attempt. Never retry a recorded dead end. One line per attempt keeps the ledger bounded.
   - **History Bisection On Demand**: when a bug's introduction point is unknown, the repo has git history, and the failing condition is scriptable, write the condition as an executable check first (a script that exits non-zero when the bug is present) and hand it to `git bisect run` over the suspect range instead of digging history by hand. The check contract is git's: exit 0 for good commits, non-zero for bad, 125 to skip unbuildable ones. Record the located introducing commit and the check script in the diagnosis.
2. **Red Phase**:
   - Write exactly one test for the next unsatisfied requirement, starting from the simplest base case.
   - Ensure the test compiles and executes. A compilation, syntax, or module-loading error is not a valid Red phase.
   - If the target interface or callable does not exist yet, add a minimal stub returning a default value or raising a not-implemented error so the test runs and fails on its assertion.
   - When implementing an interface with multiple operations, stub all operations not currently under test with minimal defaults. Give each operation its own dedicated Red phase later.
   - Verify that the test fails for the exact expected reason and emits a clear, human-readable failure message.
   - Never keep a test that passes on its first run. If a new test passes immediately, adjust the setup or assertion until it fails first, proving that the test actually verifies the requirement. Do not rationalize an immediately passing test as a confidence check.
3. **Green Phase**:
   - Write the minimum production code required to make the failing test pass.
   - Do not add speculative guards, unrequested validation, or extra branches that are not demanded by a failing test. If a guard or edge case is necessary, write a failing test that requires it first.
4. **Refactor Phase**:
   - Simplify and clean up both production code and test code while keeping all tests passing.
   - Extract duplicated setup, improve naming, and clarify structure before moving to the next requirement.
5. **Pass-Through Verification Technique**:
   - When verifying that a caller forwards a parameter or context object to a collaborator, write the test asserting the correct value, then temporarily alter the production code to pass an incorrect value.
   - Observe the test failure to confirm a genuine Red phase, then restore the correct production value to reach Green.
   - Never invert the test assertion itself to manufacture a Red phase; inverting an assertion only proves the assertion syntax can fail, not that the test catches a production regression.
6. **Scoped Test Execution**:
   - Run only the targeted test file or single test case during Red-Green-Refactor cycles to keep feedback fast and output low-noise.
   - Capture test output so it can be inspected without re-running the test suite unnecessarily.
   - Run broader test suites only after completing a batch of related edits or when changes have cross-cutting impact.
   - **Per-agent test sampling**: for in-flight iterations on large suites, run a deterministic random slice (e.g. 1-10% of tests, selected by `sha256(agent_seed + "::" + test_id) mod N == 0`). The slice is stable per agent but different across agents, so the union covers everything. Full suite stays mandatory at done-gates (before commit, before report); sampling is for iteration speed only.
7. **Validate Before Committing**:
   - Before a commit, validate the candidate on an isolated copy of the change (a clean checkout or a throwaway copy of the worktree) and run every required check there: the full test suite and any other engineering checks the project defines.
   - Commit only when all checks pass on the isolated copy. When a check fails, convert the failure into a structured diagnosis (symptom, cause, responsible variable) and re-enter the protocol; never commit a candidate that fails a check.
8. **Digest Verbose Test Output**: When a test suite produces large output, delegate the run to a worker or write output to a file and return only a digest to the working context: total tests, passed, failed, and one line per failure with the assertion message. Full traces stay in the worker's context or on disk.
9. **Quiet Pass, Loud Fail**: Run each verification (typecheck, lint, tests) with output captured and surface only the outcome: `cmd > /tmp/check.log 2>&1 && echo PASS || { tail -n 30 /tmp/check.log; exit 1; }`. On pass, one short line at most (or nothing); on fail, the error text reaches the context immediately so the agent self-corrects. Never hide failure evidence.

---

## 3. Assertion & Test Design Rules

1. **One Logical Assertion Per Test**:
   - Design each test so it can fail for only one reason: a single aspect of the system under test did not behave as expected.
   - Multiple unrelated assertions in one test obscure failure causes and hide subsequent failures behind the first failing check.
   - When multiple checks verify a single logical concept, collapse them into a single collection comparison, structural equality check, or grouped multi-assertion scope that reports all failures together rather than aborting on the first failure.
   - In behavior-driven test hierarchies, split distinct outcomes into separate test blocks sharing a common setup rather than stacking assertions inside one test block.
2. **Self-Explanatory Failure Messages**:
   - Use descriptive constraint or matcher expressions so failure output states the expected condition and actual value clearly.
   - Avoid bare boolean truth assertions that fail with uninformative messages such as expected true to be false. Assert against concrete values, states, or domain predicates instead.
   - Do not use silent precondition assumptions that skip tests when unmet; write explicit tests for prerequisites instead.
3. **Intent-Revealing Test Names**:
   - Name tests after desired domain behavior and intent, never after internal method names or implementation details.
   - When using nested situational blocks, ensure outer context descriptions and inner outcome descriptions read together as a coherent, grammatically complete sentence.

---

## 4. Test Architecture, Isolation & Layout

1. **Hide Implementation Details Behind Behavioral Abstractions**:
   - Extract system-under-test creation into a dedicated factory helper even when construction is simple, protecting tests from future constructor or parameter refactoring.
   - Wrap user-interface components, HTTP endpoints, and complex subsystems in behavioral view objects or test-case helpers that expose domain actions and queries.
   - Never leak raw test-harness wrappers into test assertions, and never assert directly against internal component properties, raw markup selectors, or private state when a public behavioral path exists.
   - Reach desired states by invoking public operations rather than mutating internal fields directly.
3. **Adaptive Test Structure**:
   - Use flat, direct unit tests when setup requires only one to three simple steps.
   - Use nested situational blocks when setup is complex or when one situation leads to multiple distinct outcomes.
   - Limit nesting depth to at most two situational levels below the top-level file scope, and let child blocks build additively on parent setup rather than replacing it.
   - Do not instantiate heavy domain objects at outer file or suite discovery scope; instantiate all test data inside setup hooks or individual tests.
   - Do not nest multiple component-mounting or system-initialization calls across stacked setup hooks; use a dedicated situational block for each distinct initialization mode.
4. **Dependency Injection Over Module Interception**:
   - Avoid global module-loader mocking or runtime import hijacking that breaks under production build pipelines.
   - Pass dependencies explicitly through constructors or parameters and supply lightweight test doubles or fakes in setup hooks.
   - Initialize spies and test doubles inside per-test setup hooks rather than suite-level one-time hooks so state never leaks between tests.
   - Never add speculative asynchronous wait or tick-flushing calls to tests unless a failing test proves they are required; when required, encapsulate them inside test helpers.

---

## 5. Domain Modeling, Type Safety & Defensive Design

1. **Rich Domain Model Separated from Infrastructure**:
   - Maintain a strict boundary between pure domain models and external infrastructure (transport layers, databases, user-interface frameworks, cloud services).
   - Keep entrypoints and controllers thin: parse input, invoke domain operations, and return results.
   - Prefer domain value objects over raw primitives to encapsulate validation, prevent parameter confusion, and make concepts explicit.
2. **Event-Based Aggregate Consistency**:
   - In event-driven domain aggregates, validate commands inside the modifying operation, emit a domain event, and mutate internal state exclusively inside the corresponding event-application handler.
   - Return explicit outcome statuses for operations subject to staleness or no-op conditions, and never persist an unmodified aggregate.
3. **Explicit Nullability and Collection Query Safety**:
   - Never use type-system suppression operators to silence potential null or undefined values, not even in test code. Handle absence explicitly through guard clauses, fallback defaults, or stricter types.
   - Never use collection query operations that throw generic exceptions when an element is missing or ambiguous. Use non-throwing query variants that return an optional or default value, and handle the absent case explicitly with a domain-specific error message.
4. **Total Loops**:
   - Every loop is total: the change carries a written termination argument (fixed bound, monotone progress measure, or explicit guard). Loops whose exit depends on external state alone (depth, queue, stream) get a hard iteration cap or a progress guard, plus a test that drives the loop to its bound. Evidence: bugs-001 (RestoreDepth spun unbounded past maxDepth, wedging the Editor with a ~16MB/s log flood; fixed by a progress guard, regression test RestoreDepthBeyondTheDeepestLevelReturnsAtTheDeepestLevel).

---

## 6. Refactoring, Code Generation & Hygiene

1. **Eliminate Boilerplate Through Generation or Abstraction**:
   - When repetitive, error-prone boilerplate accumulates, replace manual repetition with compile-time code generation or well-tested structural abstractions—and test-drive the generator itself.
2. **Bottom-Up Incremental Migration**:
   - When migrating legacy modules to modern languages, type systems, or frameworks, convert leaf dependencies first in a bottom-up order.
   - Run existing tests before and after each conversion step, clean up obsolete idioms from the old paradigm, tighten access modifiers and immutability, and delete transitional type shims once conversion completes.
3. **Aggressive Dead-Code Hygiene**:
   - Delete unused code, obsolete configuration, commented-out declarations, and redundant shims immediately in dedicated cleanup commits.
4. **Concise, High-Value Documentation**:
   - Discoverability test before writing any doc or skill line: could the agent find this by reading the code? would it actually go and look? Delete what is discoverable; when deleting tool-discoverable reference material, keep the retrieval pointer (the command or path that produces it).
   - Document all non-private interfaces clearly.
   - Write brief comments that explain *why* complex logic exists, never *what* trivial code is doing.
   - Use brief guide comments in longer routines to confirm flow milestones, and avoid verbose wall-of-text commentary.
   - Write all comments and documentation in clear, direct Simplified Technical English.
   - Pyramid summaries for long documents: every document over ~50 lines carries a one-line-per-section top layer (a table of contents with one-line descriptions). Detail lives below stable heading anchors. Readers scan the top layer first and zoom into sections only where needed.
5. **Critical Corrections Land Where Sessions Reload Them**:
   - Record every behavior-changing correction (from reviews, failing tests, or incidents) in the skill or instruction text that sessions reload. A correction that lives only in notes, ticket history, or chat context is not retention: fresh sessions do not reload those channels and reintroduce the defect.
   - When a correction is also logged elsewhere (ticket report, changelog), the skill text is still the authoritative copy.
   - Prefer one short imperative line in the skill over a long note elsewhere; reload makes the short line durable.
6. **Store Only Non-Derivable Knowledge**: Write down only what would vanish unless recorded — strategy, plans, tested rules, hard-won findings, verdicts. Never persist state re-derivable from code or the environment (file counts, line numbers, class names, current status). Test: would this fact disappear if not written down? If not, leave it out. Dreaming: before a stored note is consumed as fact, verify its claims against the transcripts or Done reports that produced it; correct or delete contradicted notes and cite the contradicting evidence in the note itself. Never rewrite a note without that citation. Scope discipline (check-before-apply): every persistent behavioral note carries an explicit scope line (the situation, stakes, and reversibility it was learned in); a note lacking scope is non-transferable until scoped. Before applying a note, compare the task context to its scope and apply it only on match. Never delete history to simulate scope — scope is metadata on the note.
7. **Stable-First Skill Text**: In skill and instruction files, put invariant material (standing rules, schemas) before volatile material (dates, counters, lesson cross-references): mid-file edits to volatile text then invalidate less of the cached prompt prefix.
8. **Type-First Generated Signatures**:
   - Where a type checker exists, give generated public functions and classes explicit typed signatures first, then fill bodies; treat compile/type errors as the first red phase before any test runs.
   - Never generate untyped (dynamic/object/any) public signatures where typed ones exist; applies only where a type checker exists, and adds no new tooling.
9. **Prefer Current Idioms Over Legacy Defaults**: Training data over-represents legacy patterns, so generated code silently drifts to them. Before generating against an API or ecosystem, put current sources in context — project conventions first, then current official docs or modern examples — and write against those. When no current source is available, record that in the work report instead of shipping a guessed idiom.
10. **Capability-Assumption Audit**: Every rule in a skill encodes an assumption about what the model can't do on its own. Periodically audit rules against the model capability they assume is missing; delete rules whose assumed weakness is gone (record the assumed weakness and evidence it no longer holds before removal). Skills grow by ratchet but never shrink — the audit is the shrink. A deleted rule's token cost is paid by every session until removed.
11. **Outcome-Weighted Skill Trust**: When a self-written rule is added or revised, record the comparative evidence (same-situation runs with and without the rule, or the outcome difference it claims). Trust the rule in proportion to its measured outcome advantage — compare like situations before reinforcing a rule. Rules without comparative evidence are marked provisional and revisited. A confident but wrong rule gets the same standing as a proven one only if conviction is the criterion; outcome advantage is the criterion.

---

## 7. Atomic Version Control & Change Communication

1. **The Commit Is the Primary Unit of Change**:
   - Structure every commit as an atomic, self-contained change that does exactly one logical thing and can be understood and reviewed independently.
   - If a commit description requires conjunctions joining unrelated actions, split the commit.
   - Always bundle unit tests in the same commit as the production code they verify.
   - Keep code refactoring, dead-code removal, preparatory scaffolding, behavioral changes, and release-note entries in separate dedicated commits.
   - Never leave work-in-progress or fixup commits in a branch submitted for review.
2. **Commit Message Discipline**:
   - Write the subject line in the imperative mood, kept under 72 characters.
   - Do not use conventional-commit type prefixes; use only agreed subsystem or application scope tags when applicable.
   - Always include a concise body paragraph wrapped under 72 characters explaining the background and *why* the change is needed, written in Simplified Technical English.
   - Clearly mark preparatory commits that exist to enable subsequent commits cleanly.
3. **Release Notes and Pull Requests**:
   - Record release-note entries in a dedicated final commit for any change that affects runtime behavior, including internal framework or architecture migrations that automated tests cannot exhaustively verify.
   - Skip release-note entries for changes with zero runtime effect (tests only, comments, documentation, static types, build scripts, or dead-code removal).
   - In change descriptions, state the problem and solution in Simplified Technical English without redundantly mentioning that unit tests or release notes were added.
4. **History Review Pass**: Before reporting a ticket done, run a history review pass — squash fixup commits into the commits they correct, verify each commit message describes its change (no "wip", "oops", "fix tests" noise), and keep logical units reviewable (several small commits beat one big blob). Git history is an authored story for future readers (human or agent): rewrite and squash work-in-progress commits into a coherent, well-messaged story before delivering. Never rewrite published history others depend on — only the work's own unpushed commits.

---

## 8. Code Review & Verification Standards

1. **Prove Findings with Failing Tests**:
   - When identifying a bug, missing edge case, or migration omission during code review, provide a complete, runnable failing test case that exercises public reachable interfaces without reflection.
   - If a failing test cannot be constructed through public interfaces, re-evaluate whether the finding is a genuine defect.
   - Triage first: give every review item a one-line verdict (clear / flag) against the acceptance criteria before deep analysis. Only flagged items get full scrutiny. A flagged item may never be auto-cleared; the filter errs toward flagging.
2. **Consolidate Repeated Feedback**:
   - Never repeat identical review comments across multiple locations; state the issue once and list all affected locations.
3. **Avoid Speculative Noise**:
   - Do not demand unnecessary asynchronous ceremony, redundant null checks, or unrequested non-functional attributes when existing tests and runtime semantics already guarantee correctness.
4. **Review Agent Instructions for Machine Impact**:
   - Evaluate changes to automated agent instructions and skill definitions strictly by how they constrain and improve automated model behavior, not as casual prose for human readers.
5. **Counterexample Before Refinement**:
   - Attempt to refute each documented correctness claim by constructing a counterexample — a failing test or a concrete input that breaks the claim — before suggesting any refinement or improvement. Refutation is the first move of a review; suggestions come only after the correctness claims have been tested against counterexamples.
6. **Fresh-Context Fixes for Rejected Work**:
   - Route every fix for review-rejected work to a different agent or an explicitly fresh context — never the author of the rejected change. A rejected author revising its own output defends or minimally patches the original framing instead of re-deriving the fix.
6. **Holdout Scenario Validation**: When proving agent-written code works, validate against end-to-end scenarios stored outside the codebase and kept out of the writer agent's context (a holdout set). Run them as the acceptance step by a separate pass or agent; judge success by the fraction of scenario trajectories that satisfy the goal. Never peek at holdout content during implementation — agent-written tests "cheat and assert true"; hidden scenarios catch what self-checks miss.
7. **End-to-End as a User**: Before marking a feature done, exercise the delivered behavior through the product's actual interface the way a user would: CLI invocation for command-line tools, consumer-side API calls for services, the rendered flow for web or UI. Green unit suites and internal probes do not satisfy this check — unit tests validate units, not use. Record the exact end-to-end command or steps and the observed output in the test evidence (the `Tests:` line in ticket reports); without a user-facing surface (pure internals, tooling), say so and name the closest real-interface proxy exercised instead.
8. **Design Outputs for Verification**: Deliverables (work reports, review verdicts, generated docs, answers) carry provenance per claim — the exact command, file path, or URL each part came from — so a reviewer traces them without redoing the work. Keep claims in small checkable units and flag anything without a trusted reference to check against as `unverified:` instead of presenting it as settled. UI-visible changes include cheap demo evidence (screenshot or short recording) where the surface allows. An output the reviewer must redo the work to check is a defect in the output.
