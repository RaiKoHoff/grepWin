# CI investigation and packaging
**Read when:** investigating fork CI failures or changing executable packaging.

Use an explicit `--repo RaiKoHoff/grepWin` when investigating this fork's Actions runs with `gh`. In the investigated workspace, plain `gh run list` selected upstream stefankueng/grepWin and missed the fork's failing runs; `gh run list --repo RaiKoHoff/grepWin` returned them. Verify the repository in the returned run URL before diagnosing a failure.

The main project sets its target name to `$(ProjectName)_portable` in all four configurations (`src/grepWin.vcxproj`, lines 89-101). MSI packaging instead consumes `grepWin.exe` (`src/Setup/Setup.wxs`, line 98), and the MSIX manifest also names that executable (`src/Setup/AppXManifest.xml.in`, line 34). CI copies the built executable to the installer filename before creating the platform-named portable artifact (`.github/workflows/msbuild.yml`, lines 63-64).

Without that bridge, compilation can succeed while the combined build-and-package step fails at `Copy-Item` because `grepWin.exe` is absent. This was verified in fork run 47723260574 and reproduced for both platform output directories in an isolated PowerShell fixture.
