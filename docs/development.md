# Developing Tarty

Tarty uses [Project Kit](https://github.com/gabriel/project-kit) for the Mac project layout, package restore scripts, CI and Sparkle signing. `mise.toml` pins the tools. Edit `project.yml` and run `mise setup` to regenerate the Xcode project. Only the shared `Package.resolved` is tracked inside `Tarty.xcodeproj`. Run `mise dev` to open the generated project in Xcode.

## Where things live

| Path | Responsibility |
| --- | --- |
| `App/App.swift` | Library and Settings scenes, menu bar, appearance, termination and optional updates |
| `App/Interface` | SwiftUI split view, commands, AppKit file panels, forms, connection tools and display illustrations |
| `App/Library` | Main-actor workspace, selection, activity, operation checks and local profiles |
| `Core/Sources/AppCore` | Tart inventory, command arguments, validation, subprocesses and Homebrew detection |
| `Tests` | Hosted workspace tests and sample windows |
| `Core/Tests` | Unit tests and opt-in Tart integration tests |
| `AppIcon.icon` | Layered Icon Composer source |

The Mac UI follows [Swift Skills](https://github.com/gabriel/swift-skills/tree/ae912e5b91920b60a09c5e8599401ca9af73eaef/skills) guidance on framework ownership, forms, settings, window-scoped errors, dependencies and snapshots. The Mac app shares Hancho’s pins for [Swift Component Catalog](https://github.com/gabriel/swift-component-catalog), [Fritz](https://github.com/gabriel/fritz) and [swift-settings-ui](https://github.com/gabriel/swift-settings-ui). It uses FritzChatUI for appearance and window behavior, FritzState for SQLite, and FritzUpdates and FritzUpdateUI for optional update checks. [FormsUI](https://github.com/gabriel/swift-forms-ui) supplies native grouped editors, [ToastUI](https://github.com/gabriel/swift-toast) presents errors, and [SwiftUISnapshotTesting](https://github.com/gabriel/swiftui-snapshot-testing) renders test views.

## Build and test

Run `mise trust mise.toml` and `mise install` first. Tart is optional for compilation and ordinary tests.

| Command | Coverage |
| --- | --- |
| `mise build` | Generate and build Debug, verify the signature and load the executable with `--version`. |
| `mise test` | Run Core tests and hosted workspace tests. CI runs this after `mise build` on a macOS runner. |
| `mise test-core` | Run only the Swift package tests. |
| `mise test-ui` | Run all hosted tests with a graphical login. Write sample windows to `dist/tarty-ui`. |
| `mise smoke` | Use the installed CLI to create, configure, rename, duplicate, export, import and delete small temporary Linux machines. |
| `mise smoke-vm` | Boot a temporary host-only ARM64 Linux VM, suspend, resume, stop and remove it. Requires virtualization support. |

The smoke tasks create their own temporary `TART_HOME`. The boot test downloads the [Alpine Linux](https://www.alpinelinux.org/downloads/) virtual ARM64 installer pinned in `scripts/smoke-vm.sh`, verifies its SHA-256 digest and mounts it read-only. Set `TARTY_TEST_ISO` to an existing ARM64 Linux ISO to skip the download. Set `TARTY_SMOKE=1` when invoking `mise smoke-vm` to run both integration tests together.

Window tests use a synthetic inventory, a temporary profile database and separate preferences. ScreenCaptureKit captures only the test process’s own windows. To refresh the README images, run `mise test-ui` and copy `library.png`, `running-dark.png` and `hardware-sheet.png` into `docs/images`, renaming the last one to `hardware.png`.

## Package restore

[SwiftDepot](https://github.com/gabriel/swift-depot) restores the graph in `.build/swiftdepot` with a shared download cache in `~/Library/Caches/swiftdepot`. Set `SWIFTDEPOT_CACHE` to use a different cache. After an online build and test, try `SWIFTDEPOT_OFFLINE=1 mise build` with the same toolchain. `PROJECT_KIT_SWIFTDEPOT=0 mise build` uses Xcode’s package resolver directly.

After changing package requirements, run `mise resolve` and commit the updated Xcode lock. If the Core package gains third-party dependencies, commit `Core/Package.resolved` as well.

## Data and process boundaries

- The unsandboxed app executes the selected Tart binary as the current user. It passes arguments directly to Foundation’s `Process`. It never builds a shell command from a VM name or file path.
- The library root is `TART_HOME` or `~/.tart`. Inventory comes from `tart list --format json`. Tarty reads hardware fields from local `config.json` files to avoid updating guest access times during refresh. Tart performs VM writes. Automatic cache pruning is disabled for Tarty commands.
- To work in a scratch library, launch the binary with `TART_HOME="$(mktemp -d)" dist/Tarty.app/Contents/MacOS/Tarty`. Check **Settings → Tart** before making changes. Stop scratch guests before removing their library.
- `~/Library/Application Support/<bundle identifier>/profiles.sqlite` stores per-machine startup options, SSH username overrides and folder paths. Profiles are keyed by library and directory identity. Defaults live in the bundle’s preferences. No passwords or registry tokens are stored by Tarty.
- Activity tracks the current app session. Pending edits and transfers block quitting. Closing the app leaves running Tart processes independent. Tarty can find them again through the CLI, but it no longer knows which external sessions support suspension.

## Local packages

`mise package` stages `dist/Tarty.app` and `dist/Tarty.zip`. `mise beta` produces `dist/TartyBeta.zip`. Debug, release and beta use `dev.fritz.Tarty.debug`, `dev.fritz.Tarty` and `dev.fritz.Tarty.beta` respectively. Each staged app includes dependency notices and the package lock under `Contents/Resources/Licenses`. The staging script signs Sparkle’s nested helpers before signing the app and checks that the actual executable loads.

Local packages use ad hoc signatures. They have no update feed. If both `MAC_DEVELOPER_ID` and `MAC_NOTARY_PROFILE` are set, `mise beta` signs with the Developer ID identity and requests notarization. A future [Project Kit release configuration](https://github.com/gabriel/project-kit/blob/main/docs/mac-releases.md) would switch `mise beta` to the shared publishing workflow. This checkout has no `release.toml` or publishing credentials.
