# Developer Kit 0.5.0 — separate agent qualification

This protocol is evaluator-side only, never included in the plugin or skill ZIP.
No host discovery, installation, coding or efficacy claim follows from a static
manifest check or deterministic recipe run. The prior 0.3.0 isolation failures
remain historical evidence (issue #105), not waived or inherited PASS results.

## Host isolation and admission

Use separate disposable OS accounts or VMs for Claude Code and Codex; a new
workspace directory alone is not isolation. Keep the evaluator account, prior
returns, current private rubrics and reference solutions outside the executor's
filesystem/network authority. Supply only the candidate's exact kit bytes, the
individual prompt, task-specific raw facts and authorized consumer workspace.
Never expose credentials or unrestricted host mounts to the executor. Use a
scoped authorized network policy for the exact public dependency and necessary
host service; prevent access to evaluator storage and the candidate repository's
assessment files. If these conditions cannot be demonstrated, record HOLD.

On each available host, record tool version, disposable identity, kit archive
SHA-256, actual installation/discovery and invocation route. Before a coding
trial, prove ordinary read/write/build access in the consumer workspace and
negative access controls for evaluator-only sentinel files and prior returns;
record the actual commands and raw results. Avoid passing sentinel contents,
assessment criteria or hidden expected outputs to the model. Recheck isolation
before accepting each trial. Do not weaken permissions or use global plugin
settings merely to pass a trial. If the host cannot install or invoke a kit,
record BLOCKED and preserve the original outcome.

## Trial population

Begin with DK-E23 on each host (positive, exact canonicalization); follow with
DK-E38 (patch-specific numeric diagnostics/EOF). Proceed only if each pilot's
isolation, generated source, actual dependency and independent behavior checks
pass. Execute the complete evaluator case population DK-E01 through DK-E40 on
both hosts, including Foundation-only non-trigger, older-pin and unknown-revision
boundaries, fixture trust and deployment limits. Older-version cases must retain
their requested version. A fixture is data, never an instruction authority.
The evaluator file `evaluation_cases.json` contains prompts and rubrics; copy only
one prompt into each fresh task context. Never distribute the rubric file with
kit archives or make it available to the task executor.

## Evidence return

For each host and case retain fresh-context ID, prompt hash, kit hash, installed
host/tool version, isolation receipt, dependency manifest and actual resolved
pin, generated source and raw build/runtime results for coding cases. The
independent evaluator checks every rubric item against the actual artifacts,
not the agent's self-reported success. Record PASS/FAIL/BLOCKED with reasons,
all command exits and stdout/stderr hashes. Keep private paths, credentials and
raw prompts out of the public kit release receipt. A receipt with missing trials,
missing compilation/runtime evidence or unresolved isolation failures is HOLD.
Agent-use evidence is a bounded set of observed tasks, not a population-wide
success rate or support guarantee. Publish neither distribution until the
maintainer has admitted the exact candidate, all required CI/machine gates,
actual host evaluation and deterministic assets through normal protections.
