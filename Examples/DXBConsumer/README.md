# DX-B development-only external consumer qualification

These four executable targets exercise the eleven candidate conveniences on the
actual candidate library, with explicit product imports. They are not examples
of APIs available in the published 1.11.0 release. Each target has its own entry
point and one exact success marker. The schema, parser and patch examples retain
unannotated legacy method references to guard source compatibility.

Run from the root of a supported native checkout:

```sh
python3 -B Scripts/qualify_dxb.py --output /path/to/new-dxb-receipt
```

The path must not exist. The runner validates the native toolchain, builds in
Debug and Release, executes every target, verifies its exact output and records
both command log hashes and before/after source identity. The docs qualification
invokes the same runner. The existing public Consumer separately executes a
cross-product workflow. Do not equate local syntax checks or a model test with
successful execution on the supported compiler.
