<img src="docs/images/icon.png" width="88" alt="">

# TartyTime

[Website](https://tartytime.gabrielh-612.workers.dev/) · [Download the signed beta](https://tartytime.gabrielh-612.workers.dev/download/beta) · [Quick start](https://tartytime.gabrielh-612.workers.dev/#start)

TartyTime is a native macOS app for [Tart](https://tart.run/) virtual machines. Search your library, configure a guest and open an SSH session from one window. TartyTime uses the same machines and image cache as the command line.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/running-dark.png">
  <img src="docs/images/library.png" alt="TartyTime showing local machines, cached OCI images, and the selected guest’s start controls and hardware">
</picture>

## Get started

Use an Apple silicon Mac with macOS 15 or later. Open the disk image and drag TartyTime to Applications. If you used a private Tarty trial, quit it and install TartyTime manually once. The two apps share settings and machine profiles, and only TartyTime uses the public update server.

Open TartyTime and choose an existing Tart installation or install Tart with Homebrew from the setup screen. The [Tart quick start](https://tart.run/quick-start/) also covers manual installation, available images and guest access.

**We recommend Tart 2.43.0 or newer in the 2.x series.** TartyTime can manage machines starting with 2.40.0. Some actions require later safeguards against overwriting a VM. With Tart 2.6.1 through 2.39.x, TartyTime opens the library read-only to protect saved startup and folder settings. Check the detected version or choose another copy under **Settings → Tart**. See [Tart compatibility](docs/development.md#tart-compatibility) for individual features and macOS requirements.

To build a local copy, install [mise](https://mise.jdx.dev/) and select Xcode with Swift 6.3 or later. Run these commands from the checkout.

```sh
mise trust mise.toml
mise install
mise package
open dist/TartyTime.app
```

This builds an ad hoc signed app for your Mac. No signing account, update service or background daemon is required.

## Updates

Signed distributions check for updates automatically. Open **TartyTime → Settings → Updates** to see the installed version, turn automatic checks on or off, or switch channels. **Release** receives stable builds. **Beta** also receives prereleases. TartyTime remembers the choice across installations. Choose **TartyTime → Check for Updates** to check immediately.

Local builds leave update checks disabled. See [Mac releases](docs/releases.md) for the signed installer and feed workflow.

## Create a machine

Press **⌘N** and choose a starting point.

| Source | What happens |
| --- | --- |
| Image | Choose a sample, paste an OCI reference or pick a cached image. Tart downloads missing layers and makes a local copy. |
| macOS | Select a local IPSW or let Tart download a compatible restore image. |
| Linux | Choose an ARM64 ISO to start the installer in a window, or create an empty disk and use **Machine → Start with ISO** later. |
| Import | Restore a `.tvm` archive under a new name. |

You can also drop a single archive or installer onto the library, or open it with **⌘O**. Review the form before creating the VM. Use **⇧⌘P** to download an image for later. Open **Activity** to check progress, inspect failures or cancel a transfer.

## Run and connect

- Choose **Start** or press **⌘↩** for a window. **⇧⌘↩** starts headless. Change the default in **Settings → General**.
- If the guest has an SSH server, use **Open in Terminal** or copy the command once its IP address appears. Set the SSH username globally or per VM. Terminal handles authentication.
- **Check** next to Guest Agent runs `/bin/echo connected` through `tart exec`. This requires the guest agent inside the VM.
- To use **Suspend**, enable suspension in **Configure → Startup** before starting a VM in TartyTime. TartyTime only offers suspension for compatible sessions it started. **Resume** reattaches the same read-only installer while TartyTime remains open. After reopening the app, use **Resume with ISO** to select it again.
- Closing TartyTime leaves running guests on. Use **Stop** to request shutdown. Tart can force a stop after 30 seconds.

## Use the menu bar

Turn on **Settings → Menu Bar → Show TartyTime in the menu bar** to keep the app available after closing the library. Click the display icon to see how many local VMs are running. Click a machine’s name to open it in the library.

**Start** and **Resume** use the default mode from General. Use the adjacent arrow to choose a window or headless mode for one session. **Stop** opens a confirmation in the library. The panel remembers whether you expanded **Stopped**. To see assigned cores and memory beside each VM, turn on **Show CPU and memory** in Menu Bar settings.

<img src="docs/images/menu-bar-dark.png" width="356" alt="Menu bar panel showing a running and a suspended machine with CPU and memory, and the stopped list collapsed">

## Configure a stopped VM

Press **⌘I** to change CPU, memory, display or disk capacity. Increasing the disk cannot be undone and may require extending the guest partition. Turn on host-only networking in **Startup** to restrict network access.

<img src="docs/images/hardware.png" width="550" alt="Configure sheet with CPU, memory, disk and resolution controls">

Shared folders start read-only. Allow writing only when the guest should be able to change files on your Mac. Folder access follows a rename and stays out of duplicates and exported archives. For mounting instructions, see [Tart’s shared folder guide](https://tart.run/quick-start/#mounting-directories).

Control-click a row for **Duplicate**, **Rename**, **Export**, **Show in Finder** and **Delete**. TartyTime confirms destructive actions and checks that the selected machine hasn’t changed.

See [Development](docs/development.md) for the project layout, test commands, package pins and local build variants. Screenshots use sample machines and original display artwork.
