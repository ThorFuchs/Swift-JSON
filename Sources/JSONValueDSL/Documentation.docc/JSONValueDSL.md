# ``JSONValueDSL``

Typed authored JSON objects and arrays over the existing exact value model.

## Overview

Write `try JSON.makeObject { … }` or `try JSON.makeArray { … }` for trusted
source-authored declarations. ``JSONField`` contributes one literal key,
``JSONElement`` contributes one array value, and ``JSONElements`` explicitly
expands a list. Both builders take an optional `limits:` argument for
finalization.
Missing conditional content emits nothing. Nested arrays remain single elements.
Integer input is exact; decimals require an explicit JSONNumber. There is no implicit
Float/Double, Optional or dictionary conversion and no dotted-path interpretation.

Callbacks, typed wrappers, IR collection and staging are unmetered trusted authoring.
Only finalization is a checked operation. It uses one invocation-owned finite ledger
with iterative frames and the engine's exact admission and key index. Staging is not
an untrusted-input boundary, a live-retention/RSS cap or a whole-pipeline work report.
Use JSON's checked accumulators or strict parser for dynamic untrusted input.

Use the DSL for trusted authored Swift, not untrusted JSON text. Staging and callbacks are caller work; finite finalization is a separate checked boundary.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Authoring
- <doc:AuthoredValues>
- ``JSONField``
- ``JSONElement``
- ``JSONElements``
