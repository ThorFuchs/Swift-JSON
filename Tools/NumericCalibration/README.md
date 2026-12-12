# Numeric workload calibration (#139)

Run from the exact candidate checkout with the supported Swift compiler:

```sh
swift run -c release --package-path Tools/NumericCalibration NumericCalibration > numeric-calibration.json
```

Four deterministic prefix families (integer array, decimal array, exact decimal
scatter pairs, timestamp/value pairs), two finite policies and a bounded search
up to 60,000 items. `--maximum-items 64` is a small smoke run. This is a separate
consumer tool, not a root package product or dependency. Each observation uses
the actual String report parser; emitted receipt JSON is tool metadata, not an
alternate input authority. If the upper bound succeeds, no adjacent refusal is
claimed. Otherwise the search records an admitted prefix and a refused prefix
at N+1, the actual resource metric, limit and attempted usage. This is a boundary
observation for these generated inputs, not a universal maximum-size promise.
All attempts, actual byte counts, successful work and logical retention are
preserved. No elapsed-time, RSS, or cross-host performance assertion is made.

The tuned policy changes only `numericWorkUnits` and `workUnits` from the
balanced profile to their existing offline values. No library defaults or
accounting weights change. Retain the report, exact Git commit/tree, compiler
version and command exit when qualifying #139. Compare with the issue's old
measurements as a separate observation, not an identical-input comparison for
scatter/time-series documents. Never treat a syntax or cancellation failure as
a resource-bound observation.
