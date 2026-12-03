# Developing Firefly

Firefly targets macOS 13.0 and later. Use a Swift 6 toolchain with the macOS SDK (for example, Xcode 16 or later). The Swift package uses Apple frameworks only and has no external package dependencies. To publish a release locally, install the GitHub CLI (`gh`) and authenticate with an account that can push to the destination repository and publish releases.

## Project structure

| Path | Contents |
| --- | --- |
| [Sources/FireflyCore](Sources/FireflyCore) | Session lifecycle, power assertions and triggers, preferences, release checks, downloads, and update installation. |
| [Sources/Firefly](Sources/Firefly) | SwiftUI menu bar scenes, Card and List views, session pickers, settings, notifications, and app lifecycle. |
| [Tests/FireflyCoreTests](Tests/FireflyCoreTests) | Swift Testing suites for session behavior, triggers, preferences, the menu model, and the updater. |
| [scripts](scripts) | Icon generation, version validation, app packaging, and local release publishing. |
| [.github/workflows](.github/workflows) | CI and release workflows. |

## Build, run, and test

Run these commands from the repository root.

```sh
swift build
swift test
swift run Firefly
```

The executable puts Firefly in the menu bar. Launch at Login, notifications, and in-place self-updates require the packaged `.app` bundle. To exercise those features, package the app, copy it to a writable Applications folder, and launch that copy.

## Package the app

```sh
./scripts/package.sh
```

The script builds a release executable, generates the app icon, assembles and signs `Firefly.app`, and writes the bundle, `Firefly-<version>.zip`, `Firefly-<version>.dmg`, and `checksums.txt` to `dist/`. The updater consumes the ZIP. The DMG includes an Applications shortcut for drag-and-drop installation.

| Option | Effect |
| --- | --- |
| `--universal` | Build for both Apple silicon (`arm64`) and Intel (`x86_64`). The default targets the host architecture. |
| `--version 1.2.3` | Set the semantic version used in the bundle and filenames. Defaults to the contents of `VERSION`. |
| `--build 42` | Set the numeric bundle build number. Defaults to `1`. |
| `--output path` | Write the bundle and release files to this directory. Defaults to `dist/`. |

Signing defaults to ad hoc. To sign with hardened runtime using a Developer ID Application certificate installed in your keychain, supply its identity when packaging.

```sh
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
  ./scripts/package.sh --universal --version 1.2.3 --build 42
```

Verify both archives from the output directory, then check the bundle signature.

```sh
(cd dist && shasum -a 256 -c checksums.txt)
codesign --verify --deep --strict dist/Firefly.app
```

## Publish a GitHub Release

### Method 1 — GitHub Actions (recommended)

Tag the intended release commit with a `v` followed by its semantic version and push the tag. For example, to release version 1.2.3 from the current commit, run the following.

```sh
git tag v1.2.3
git push origin v1.2.3
```

The [Release workflow](.github/workflows/release.yml) validates the version, runs `swift test`, packages a universal app, and publishes the ZIP, DMG, and `checksums.txt` with generated release notes. A SemVer prerelease suffix such as `-beta.1` marks the release as a prerelease.

For a manual release, open **Actions → Release → Run workflow** (`workflow_dispatch`), select the ref, and enter the version **without** the leading `v`. Select the prerelease option if needed. If the tag already exists, the workflow builds its commit. Otherwise it publishes from the selected commit. Rerunning against an existing release replaces the three assets.

### Method 2 — Local release script

```text
./scripts/release.sh <version> [--dry-run] [--prerelease] [--universal] [--repo owner/repo]
```

First run the tests and package the exact artifacts you intend to publish.

```sh
./scripts/release.sh 1.2.3 --dry-run --universal
```

A dry run writes the artifacts to `dist/` and prints the commands for the version commit, tag, push, and release. Inspect the artifacts using the verification commands above. For publishing, check out a branch, start with a clean working tree and an unused local tag, and confirm `gh auth status` succeeds. Then run the same command without `--dry-run`.

```sh
./scripts/release.sh 1.2.3 --universal
```

The script repeats tests and packaging, updates `VERSION`, commits it, creates an annotated tag, pushes the branch and tag atomically, and publishes the three assets with `gh release create`. Its tag annotation includes `(published by scripts/release.sh)`. The tag-triggered workflow recognizes the annotation and skips its own release steps, preventing duplicate publication. If the push succeeds but publication fails, use the manual workflow above for that version.

The default destination is `vczyh/firefly`. Use `--repo owner/repo` to change the push and release destination. The app’s update source remains the official repository. Use `--universal` for both architectures and `--prerelease` to explicitly mark a release. Versions with a prerelease suffix are marked automatically.

## Continuous integration

On pushes and pull requests, the [CI workflow](.github/workflows/ci.yml) runs on `macos-15`. It checks shell syntax, builds the Swift package, runs tests, packages for the runner’s architecture, verifies both archive checksums and the bundle signature, and checks that the app icon is present.

## Preferences storage

The packaged app uses `UserDefaults` in the `com.vczyh.Firefly` domain, backed by `~/Library/Preferences/com.vczyh.Firefly.plist`. Inspect the current settings with the following command.

```sh
defaults read com.vczyh.Firefly
```

To test a fresh configuration, quit Firefly, delete its saved preferences, and relaunch it.

```sh
defaults delete com.vczyh.Firefly
```
