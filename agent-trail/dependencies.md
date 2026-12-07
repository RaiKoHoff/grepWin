# Dependency versions
**Read when:** determining or updating the Boost dependency versions.

`vcpkg.json` names Boost.Regex, Boost.Iostreams and Boost.Filesystem without explicit versions (lines 2-6). Their configured versions are selected by the Git registry baseline in `vcpkg-configuration.json` (lines 2-5). Inspect each Boost port's manifest in microsoft/vcpkg at that baseline, rather than assuming the current vcpkg or Boost release is used.

For example, the [Boost.Regex port manifest in the Boost 1.92.0 snapshot](https://github.com/microsoft/vcpkg/blob/3271bb68b524141d3ce83ad24ada663f56171092/ports/boost-regex/vcpkg.json) provides the version for that dependency at that snapshot. Use the baseline currently configured in the repository and repeat for the other two ports. This establishes the configured version, not the version in an existing executable or an external installation.
