# Releasing

All products share one semantic version. Tags and GitHub releases are created
only on the maintainer's explicit instruction; CI never creates them. Version
tags are protected and cannot be moved.

1. **Candidate.** Merge everything for the release into `main` (or
   `release/1.6` for maintenance). Update `CHANGELOG.md` and add release notes in
   `Documentation/ReleaseNotes/`. Regenerate the CLI source identity with
   `python3 -B Scripts/generate_cli_identity.py` and commit it in the release
   preparation; only release commits keep that file current.
2. **Full CI.** Dispatch Native CI on the candidate ("Run workflow"). It runs the
   complete matrix including the full Git-free archive replay. Linux CI must be
   green for the same commit.
3. **Archive.** Build the source archive and verify it:
   `python3 Scripts/archive_candidate.py --output Artifacts/Swift-JSON-<version>.tar.gz`.
   Dispatch the "CLI programs" workflow on `main` at the same commit. It builds the
   `swift-json` archives for macOS and Linux, installs each on fresh systems and signs
   their provenance. Download them with
   `gh run download RUN --pattern 'cli-program-*' --dir Artifacts`.
   On a Mac with the "Developer ID Application" certificate and a stored notary login
   (`xcrun notarytool store-credentials swift-json-notary`), sign the macOS archive and
   have Apple notarize it: `python3 Scripts/notarize_cli.py ARCHIVE --output DIRECTORY`.
   Release the archive it writes; certificate and login never leave that Mac.
4. **Tag and release.** After the maintainer's go, create an annotated tag at the
   exact commit, then a GitHub release with the notes, the source archive, the
   compiled DocC archive from the `docs` lane, the `swift-json` archives and SHA-256
   checksums.
5. **Verify.** Resolve the new tag from a separate SwiftPM consumer. The Developer
   Kit workflow's post-release job can be dispatched for the exact-tag check.
6. **Website.** Run Native CI on `main` ("Run workflow"). It rebuilds
   [the documentation site](https://thorfuchs.github.io/Swift-JSON/) from the new tag
   and publishes it; `build-info.json` there names the version and commit. If a gallery
   output changed on purpose, update `Examples/Gallery/Expected/` first.

Older release and qualification procedures are kept at commit
[`b6dfadf`](https://github.com/ThorFuchs/Swift-JSON/blob/b6dfadf9de8653a3a5cb6ad44199d566f0232b3d/RELEASING.md).
