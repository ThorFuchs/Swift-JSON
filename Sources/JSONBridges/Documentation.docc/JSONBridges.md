# ``JSONBridges``

Opt-in native conversions with explicit mathematical fidelity and finite admission.

Available from the 1.4.0 tag and in the published 1.5.0 release. This module depends only on JSON. Import both modules explicitly; there is no
re-export, automatic core conformance or Foundation serialization authority.
All five methods delegate to existing JSONNumber operations. Original code is
Apache-2.0; no new upstream adaptation or external dependency is introduced.

Use JSON core exact values and scoped conversions first. Opt into the bridge module only for trusted native construction or policy-explicit conversion. It does not replace strict parsing or the native Codable implementation.

## Topics

### Developer tasks

- <doc:DeveloperTasks>

### Choosing a conversion

- <doc:NumericFidelity>
