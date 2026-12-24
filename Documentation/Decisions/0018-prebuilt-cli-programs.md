# ADR 0018: Prebuilt `swift-json` programs

- Status: accepted for 2.1.0 (issue #160, second part)

## Context

Using `swift-json` meant installing Swift and building the package. The program is not
one file: the schema commands read nine official meta-schemas from a resource bundle and
check their hashes. A copied binary without that bundle formats JSON but cannot validate.

## Decision

1. Releases carry one archive each for macOS arm64, Linux arm64 and Linux x86_64. An
   archive holds the program, the bundle beside it, completion scripts and licenses.
   The same files always give the same archive bytes.
2. Linux programs link the Swift runtime and Foundation statically and are built on
   RHEL 9 (UBI), whose glibc 2.34 is the oldest among the supported systems. The
   packaging script refuses a program that needs a newer glibc. This needs Swift 6.4.1
   or later: 6.4.0 leaves CoreFoundation and ICU out of the static link.
3. Every archive is installed before it is offered: unpacked into an empty directory,
   started through a link with an empty environment. On Linux this happens in Ubuntu
   22.04, Debian 12 and AlmaLinux 9 images without Swift or network.
4. The workflow runs when packaging inputs change and when dispatched. A dispatch on
   `main` also signs build provenance. It never publishes; the maintainer attaches the
   archives to the release.
5. The macOS program is signed with a Developer ID and notarized on the maintainer's Mac
   (`Scripts/notarize_cli.py`), after the workflow built and tested it. The certificate
   and the notary login stay in that Mac's keychain instead of becoming repository
   secrets. The price: the released macOS archive differs from the one the workflow
   attested, so its proof of origin is Apple's signature, not the provenance.

## Not decided here

- **Homebrew** needs its own tap repository. It can use these archives without changing
  them.
- **Intel Macs and Alpine:** no archive until someone asks. Building from source works on
  Intel Macs; musl would need its own port of the I/O layer.

## Consequences

- Apple's notary ticket cannot be attached to a program that is not an app. macOS looks it
  up online the first time a copy downloaded by a browser starts.
- An unpacked Linux program is about 64 MB, mostly Foundation's ICU data; the download
  is about 24 MB.
- The bundle has to stay next to the program. The install test covers the link that
  package managers create.
