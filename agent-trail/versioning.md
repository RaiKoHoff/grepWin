# Version metadata and local builds
**Read when:** modifying About version display, CI version generation, or local build setup.

The About dialog reads compile-time `GREPWIN_VER*` macros from `version.h` (`src/AboutDlg.cpp`, lines 52–54; `src/version.in`, lines 8–12). The CI workflow generates `src/last/version.h` before MSBuild: `WCREV` is the full-history commit count and `WCDATE` is the first seven characters of `GITHUB_SHA`, so the displayed “date” is a short commit ID rather than a calendar date (`.github/workflows/msbuild.yml`, lines 51–62). `src/last/version.h` is also the Visual Studio fallback and defines version `1.0.0.0` and date `no date` (lines 7–18); local IDE builds need version generation first for CI-like About metadata.

The NAnt `VersionInfo` target is a separate local generation path: `GitWCRev.exe` fills `version.build.in`, then `default.build` writes the expanded template to the generated src/version.h before building (`versioninfo.build`, lines 4–14; `default.build`, lines 50–71 and 200). The CI workflow also generates the MSI include from `src/Setup/VersionNumberInclude.in.wxi`.
