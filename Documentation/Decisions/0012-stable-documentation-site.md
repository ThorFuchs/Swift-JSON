# ADR 0012: The website documents the latest stable release

- Status: proposed (#226)

## Context

The website was built from `main`. Between releases it described API that no published
version has, and its landing page could only point to the stable release next to it.
Issue #226 asks for one site that documents the latest stable release at the level of
the Swift Math Engine site, with examples that are checked against that release.

## Decision

1. The published site documents the tag of the latest stable GitHub release. Catalogs,
   source links, developer guide and gallery results come from that commit. The page
   design, gallery programs and scripts come from the checkout that builds the site,
   and `build-info.json` records both commits.
2. The build stays in the docs lane of Native CI, on the same Mac and toolchain as the
   qualification, and Native CI stays the only publisher. The candidate site of the
   checkout is still built and checked, labeled as a preview, and never published.
3. The publish job rechecks release and tag commit right before the deployment.
4. `channel` in `build-info.json` is `stable` for the published site. Existing keys keep
   their names and meaning; `source_commit` and `source_version` describe the documented
   source, as before.
5. The landing page is rendered by Python's standard library from templates adapted from
   Swift Math Engine. There is no site framework.

## Consequences

- A change on `main` reaches the website with the next release. Fixes to the design or
  the gallery reach it with the next Native CI run on `main`.
- Gallery programs may only use API of the latest stable release.
- The docs lane takes a few minutes longer because it compiles a second source tree.

## Limits

- The release tag was qualified when it was released. The docs lane does not repeat its
  test matrix; it compiles its catalogs strictly and runs the gallery and the CLI
  commands against it.
- After a release, a maintainer has to run Native CI on `main` once. Publishing from the
  release event would need another rule in the `github-pages` environment.
- There is one version of the site. Older releases stay available as DocC archives on
  their release pages.
