# Developing TartyTime

TartyTime uses [Project Kit](https://github.com/gabriel/project-kit) for the Mac project layout, package restore scripts, CI and Sparkle signing. `mise.toml` pins the tools. Edit `project.yml` and run `mise setup` to regenerate the Xcode project. Only the shared `Package.resolved` is tracked inside `TartyTime.xcodeproj`. Run `mise dev` to open the generated project in Xcode.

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
| `website/public` | Landing page, native app tour, installation help, artwork and locally hosted fonts |
| `website/worker.js` | Signed Sparkle feed, channel downloads and resumable installers |

The Mac UI follows [Swift Skills](https://github.com/gabriel/swift-skills/tree/31b1145723523cf11bf55ce6e5a48107d1b4b185/skills) guidance on framework ownership, forms, menu bar panels, settings, window-scoped errors, dependencies and snapshots. The Mac app shares Hancho’s pins for [Swift Component Catalog](https://github.com/gabriel/swift-component-catalog), [Fritz](https://github.com/gabriel/fritz) and [swift-settings-ui](https://github.com/gabriel/swift-settings-ui). It uses FritzChatUI for appearance and window behavior, FritzState for SQLite, and FritzUpdates and FritzUpdateUI for optional update checks. [FormsUI](https://github.com/gabriel/swift-forms-ui) supplies native grouped editors, [ToastUI](https://github.com/gabriel/swift-toast) presents errors, and [SwiftUISnapshotTesting](https://github.com/gabriel/swiftui-snapshot-testing) renders test views.

## Build and test

Run `mise trust mise.toml` and `mise install` first. Tart is optional for compilation and ordinary tests.

| Command | Coverage |
| --- | --- |
| `mise build` | Generate and build Debug, verify the signature and load the executable with `--version`. |
| `mise test` | Run Core, hosted workspace, update preference and release tests. CI runs this after `mise build` on a macOS runner. |
| `mise test-release` | Check the release settings against the pinned Project Kit and run the website and Worker tests. Requires Node.js and no distribution credentials. |
| `mise test-core` | Run only the Swift package tests. |
| `mise test-tart` | Download and verify pinned Tart releases and exercise their CLI against disposable libraries. CI runs this separately. |
| `mise test-ui` | Run all hosted tests with a graphical login. Write sample windows to `dist/tartytime-ui`. |
| `mise smoke` | Use the installed CLI to create, configure, rename, duplicate, export, import and delete small temporary Linux machines. |
| `mise smoke-vm` | Boot a temporary host-only ARM64 Linux VM, suspend, resume, stop and remove it. Requires virtualization support. |

The smoke tasks create their own temporary `TART_HOME`. The boot test downloads the [Alpine Linux](https://www.alpinelinux.org/downloads/) virtual ARM64 installer pinned in `scripts/smoke-vm.sh`, verifies its SHA-256 digest and mounts it read-only. Set `TARTYTIME_TEST_ISO` to an existing ARM64 Linux ISO to skip the download. Set `TARTYTIME_SMOKE=1` when invoking `mise smoke-vm` to run both integration tests together.

Window tests use a synthetic inventory, a temporary profile database and separate preferences. ScreenCaptureKit captures only the test process’s own windows. To refresh the README images, run `mise test-ui` and copy `library.png`, `running-dark.png`, `menu-bar-dark.png` and `hardware-sheet.png` into `docs/images`, renaming the last one to `hardware.png`.

For the website, review the same fixtures and the new machine sheet before exporting them as WebP. Keep personal VM names, paths, and addresses out of public images.

```sh
for shot in library running-dark new-sheet hardware-sheet; do
  cwebp -lossless -m 5 "dist/tartytime-ui/$shot.png" -o "website/public/$shot.webp"
done
```

## Check the packaged app with a live image

This optional check downloads a public image and boots a guest. Close other TartyTime windows, build with `mise package`, then launch a separate library from the checkout.

```sh
scratch=$(mktemp -d)
mkdir "$scratch/Shared"
echo "TartyTime folder check" > "$scratch/Shared/hello.txt"
echo "$scratch"
TART_HOME="$scratch/Library" dist/TartyTime.app/Contents/MacOS/TartyTime
```

1. Confirm **Settings → Tart** shows the temporary library. Use **Pull Image → Choose Image → Debian**. Inspect progress in Activity, then create a local VM from the cached tag.
2. In **Configure → Startup**, enable host-only networking and turn off clipboard sharing and audio. Add only the temporary `Shared` folder. Leave **Read only** on.
3. Start headless with **⇧⌘↩**. Verify that TartyTime displays the guest’s IP address and that **Guest Agent → Check** reports **Connected**. If SSH is configured, connect with a test account.
4. Follow [Tart’s Linux mounting instructions](https://tart.run/quick-start/#accessing-mounted-directories-in-linux-guests). Confirm the guest can read `Shared/hello.txt` and cannot create a second file in the shared folder. Unmount it and end any client sessions.
5. Stop the VM, rename it and check that its share is still listed. Duplicate it and check that the copy has no shares. Delete both stopped test machines and remove the image from the temporary cache.
6. Quit TartyTime. Verify `TART_HOME="$scratch/Library" tart list` is empty before removing the temporary directory printed above.

## Package restore

[SwiftDepot](https://github.com/gabriel/swift-depot) restores the graph in `.build/swiftdepot` with a shared download cache in `~/Library/Caches/swiftdepot`. Set `SWIFTDEPOT_CACHE` to use a different cache. After an online build and test, try `SWIFTDEPOT_OFFLINE=1 mise build` with the same toolchain. `PROJECT_KIT_SWIFTDEPOT=0 mise build` uses Xcode’s package resolver directly.

After changing package requirements, run `mise resolve` and commit the updated Xcode lock. If the Core package gains third-party dependencies, commit `Core/Package.resolved` as well.

## Tart compatibility

TartyTime uses Tart’s command-line interface. `TartVersion` keeps the release checks shared by the UI and the command builder. TartyTime checks `tart --version` before using the selected executable and repeats the check when the file or Homebrew symlink changes. Stable, newer 2.x versions can run with the same contract. Unrecognized version strings, prereleases and new major versions stop at the version check. Choose a supported copy in **Settings → Tart** and refresh the library.

| First Tart release | What TartyTime can do |
| --- | --- |
| [2.6.1](https://github.com/openai/tart/pull/742) | Browse local VMs and cached images. The JSON inventory reports capacity and allocated space separately. |
| [2.40.0](https://github.com/openai/tart/pull/1292) | Manage existing machines. Older releases can round the directory timestamp TartyTime uses to match saved profiles when opening a VM. |
| [2.40.1](https://github.com/openai/tart/releases/tag/2.40.1) | Clone or duplicate without replacing a destination that appeared during the operation. Host-only networking on these and later releases requires macOS 26 or later. |
| [2.41.0](https://github.com/openai/tart/releases/tag/2.41.0) | Keep the display resize preference on unrelated hardware edits. On 2.40.x TartyTime passes the current setting explicitly. |
| [2.42.0](https://github.com/openai/tart/releases/tag/2.42.0) | Import without overwriting, rename with a running-VM check, and preserve Linux machine identifiers. Linux suspension requires a VM with an identifier. |
| [2.43.0](https://github.com/openai/tart/releases/tag/2.43.0) | Create a VM without overwriting an existing destination and preserve display pixel density on hardware edits. |

Tart can rewrite a VM configuration when starting or duplicating a machine to avoid a MAC address conflict. TartyTime checks for newer Linux identifiers and display pixel density before these actions as well as hardware edits. It never retries a failed operation with weaker flags.

Inventory decoding ignores additive fields. Missing sizes stay unavailable. An unknown or contradictory state disables local VM actions. A false `Running` value alone could also describe a suspended VM. Invalid identities or a changed JSON envelope fail the refresh, leave the previous rows visible and disable actions.

When reviewing a new release, run `TARTYTIME_TEST_TART=/absolute/path/to/tart mise test-core` to check its real JSON and configuration round trip without booting a guest. Run `mise smoke` and `mise smoke-vm` with the release installed for full lifecycle coverage. Review upstream changes to command flags, overwrite protection, VM identity and saved configuration before adjusting the policy. Keep a prior release in `mise-tasks/test-tart` when updating the verified archive checksums.

## Data and process boundaries

- The unsandboxed app executes the selected Tart binary as the current user. It passes arguments directly to Foundation’s `Process`. It never builds a shell command from a VM name or file path.
- The library root is `TART_HOME` or `~/.tart`. Inventory comes from `tart list --format json`. TartyTime reads hardware fields from local `config.json` files to avoid updating guest access times during refresh. Tart performs VM writes. Automatic cache pruning is disabled for TartyTime commands.
- `~/Library/Application Support/<bundle identifier>/profiles.sqlite` stores per-machine startup options, SSH username overrides and folder paths. Profiles are keyed by library and directory identity. Defaults live in the bundle’s preferences. No passwords or registry tokens are stored by TartyTime.
- Activity tracks the current app session. Pending edits and transfers block quitting. Closing the app leaves running Tart processes independent. TartyTime can find them again through the CLI, but it no longer knows which external sessions support suspension.

## Local packages

`mise package` stages `dist/TartyTime.app` and `dist/TartyTime.zip`. `mise beta-local` produces `dist/TartyTimeBeta.zip`. Debug, release and local beta use `dev.fritz.Tarty.debug`, `dev.fritz.Tarty` and `dev.fritz.Tarty.beta` respectively. Each staged app includes dependency notices and the package lock under `Contents/Resources/Licenses`. The staging script signs Sparkle’s nested helpers before signing the app and checks that the actual executable loads.

Local packages use ad hoc signatures and omit the feed. [Project Kit handles signed distributions](releases.md), including the Apple notarization profile, Sparkle signing and update verification. Use `mise trial-release VERSION BUILD` on the signing Mac for a private test. **Running `mise beta` without arguments publishes immediately from the merged tip of main.**
