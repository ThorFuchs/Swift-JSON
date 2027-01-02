# Troubleshooting

- **No local Swift executor:** provide version-matched guidance and mark compilation
  unrun. Plugin availability in a conversational host does not provide Xcode or Swift.
- **Unsupported compiler or Apple SDK:** record the actual version and missing
  requirement. 1.14.0 and later need Swift 6.2, earlier releases 6.4. Do not lower language mode 6
  or the macOS 15 / iOS 18 minimums to make examples compile.
- **Missing module:** inspect the resolved source's Package.swift and the target's
  explicit product dependencies. `JSONNavigation` and `JSONHTML` exist only in 1.x,
  `JSONRendering` and `JSONFoundationModels` since 2.0, `JSONCommands` since 2.1,
  `JSONCodeGen` since 2.2. The [version table](versions.md) covers older additions.
- **`…WithReport`, `Field`, `Schema` or `jsonNumber()` not found:** 1.x code on 2.x.
  Follow [migration](migration.md).
- **Switch must be exhaustive:** failure codes are open since 2.0; add `default`.
- **`error` is `any Error` in a closure:** write `do throws(JSONFailure)` or cast.
- **Cancelled work is reported as bad input:** the catch chain expects
  `CancellationError`; test `JSONFailure.isCancellation` first.
- **Macro plugin fails to build:** the macro package needs swift-syntax 602 to 604. Check
  for another dependency that pins a different range before changing versions.
- **Unknown signature:** use the immutable source map or matching checkout. Do not
  invent a synonym, unsafe reflection or fallback engine.
- **Inexact conversion:** retain JSONNumber, choose a wider exact integer when
  appropriate, or make finite rounding an explicit application decision.
- **Schema false versus error:** inspect isValid only on completed results.
  Preserve thrown resource/cancellation errors. diagnosticsComplete describes
  diagnostic collection, not semantic evaluation completion.
- **Draft 7 or 2019-09 schema fails with a dialect error:** set
  `JSONSchemaOptions.compatibility` explicitly (2.2). What would be read differently still fails.
- **Work exhaustion:** retain the violated metric. Reduce input/scope, choose a
  justified finite policy, or return the error. Do not reset a nested helper.
- **Store build fails:** read `JSONStoreFailure.code`, `phase` and `path`. Fix the
  profile or data; do not disable reference checks or invent missing records.
- **Old position refused:** a rebuilt store issues new positions; look them up again.
- **Stream ends early:** check the actual framing, consume to the required EOF,
  and distinguish earlier yielded records from certification of later syntax.
- **Host does not discover the skill:** confirm its documented repo-scoped path in
  a disposable workspace. Do not change personal/global settings as a side effect.
  Manifest validation, discovery, installation and useful execution are distinct.

Report the dependency commit/tree, commands and actual exits. No successful build
establishes a new performance, RSS, platform or conformance guarantee.
