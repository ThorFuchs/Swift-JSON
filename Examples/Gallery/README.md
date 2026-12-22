# Documentation gallery

The programs, inputs and commands that the [documentation site](https://thorfuchs.github.io/Swift-JSON/#gallery)
shows. One order runs through every example.

| Path | Content |
| --- | --- |
| `Gallery.json` | The programs and `swift-json` commands, with their inputs and exit status |
| `Inputs/` | The files they read; also published at `/Swift-JSON/gallery/inputs/` |
| `Sources/` | One complete program per example |
| `Expected/` | The reviewed output of each program and command |

Run one yourself:

```sh
cd Examples/Gallery/Inputs
swift run --package-path .. SchemaDiagnostics
```

`Scripts/documentation_gallery.py` builds this package against the documented source,
runs everything and fails when an output differs from `Expected/`:

```sh
python3 -B Scripts/documentation_gallery.py --output .build/gallery           # check
python3 -B Scripts/documentation_gallery.py --output .build/gallery --write   # accept, then review the diff
```

The site documents the newest stable release, so the programs must also compile against
that release. Use an API here only once a stable release has it. If a coming release
changes an output on purpose, keep the old text in `Expected/<released version>/`.
