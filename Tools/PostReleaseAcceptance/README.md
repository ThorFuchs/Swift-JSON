# Published 1.12.1 post-release qualification

Scope: issue #142. Library 1.12.1 is published; these gates qualify actual public
consumption and the separate kit candidate, not another library release. The
immutable tag, product sources and release assets must not be modified.

`verify_exact_tag.py` performs anonymous HTTPS release readback of all five
sealed assets, annotated-tag and full source map verification, exact public
SwiftPM resolution and 40 canonical Debug/Release executables (80 witnesses).
It additionally builds the published `swift-json` release executable and runs
its 13-case JSONPath CLI suite and the numeric-diagnostic subprocess check.
The EOF and budget behavior introduced with 1.12.1 is exercised by the separate
Developer Kit exact-tag recipe run, since kit 0.6.0 on Swift-JSON 2.2.0. All outputs live outside any checkout.

```sh
python3 -B Tools/PostReleaseAcceptance/test_public_release.py
python3 -B Tools/PostReleaseAcceptance/verify_exact_tag.py --root /absolute/outside-checkout/run-root --return-dir /absolute/returns
```

The `Developer Kit exact tag` workflow runs both this and the independent kit
job on the supported native runner. The kit job targets the
kit's own library version, checks all ordered assertion identities in Debug and Release, exact Git-object source bindings,
full resolved source inventory and two reproducible packages. It does not
perform agent evaluation or publication. Official local schema validation and
host manifest/discovery, installation and coding trials remain separate.

See the [agent acceptance protocol](../DeveloperKitAcceptance/AGENT-QUALIFICATION.md)
for the evaluation boundary. Do not mark an unexecuted or blocked gate passed.
