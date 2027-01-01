# Mac releases

Tarty uses Project Kit's managed XcodeGen workflow. `release.toml` holds the public release configuration. Project Kit and the CI caller use the same Git revision. Change the revision and archive SHA-256 together. Review the [Project Kit release guide](https://github.com/gabriel/project-kit/blob/090668dde78866980c099422a194922ee459cb94/docs/mac-releases.md) before upgrading.

## Signing Mac

Use an Apple silicon Mac with Xcode, mise, librsvg, Node/npm and GitHub CLI. Trust the reviewed `mise.toml` and run `mise install`. Credentials stay on the Mac, outside the checkout and GitHub Actions.

- Developer ID Application and the `REL` notarization profile use the same team Keychain as Hancho.
- The Ed25519 account `tarty` is unique to Tarty. Restore its existing key from a secure backup if needed. Replacing it would interrupt updates for installed copies.
- On a newly provisioned Mac run `mise check-release-credentials --enable` once. Project Kit checks all three credentials before creating the app-specific `tarty-enabled` marker in `~/Library/Application Support/Fritz Release`. Repeat `mise check-release-credentials` to check the active setup.

## Test without publishing

From a clean local commit run the following to notarize two test installers and extend the first signed feed.

```sh
mise trial-release 0.1.0-beta.1 2
mise trial-release 0.1.0 3 --previous dist/trials/0.1.0-beta.1/appcast.xml
```

Project Kit submits the app and disk image to Apple and verifies the stapled results with Gatekeeper. Inspect each installer, checksum, signed feed and working files under `dist/trials/VERSION`. Repeating a command from the same commit resumes that trial. Trials cannot be published with `mise publish` and do not reserve production versions.

Signing uses Xcode's locked packages in `.build/distribution`. Project Kit adds the version, shared bundle identifier `dev.fritz.Tarty`, channel, public key and signed-feed policy to the staged copy. `scripts/notices.sh` adds app-specific licenses. Ordinary SwiftDepot builds and `mise beta-local` need no secrets and never receive a feed.

## Update host

`website/` contains a generated Cloudflare Worker with the private R2 binding `tarty-updates`. The origin in `website/wrangler.json` must match `release.toml`. Test the worker and run a deployment dry run with no public changes.

```sh
npm --prefix website ci --ignore-scripts
npm --prefix website run build
```

Before the first public distribution, confirm the configured origin and sign in to Wrangler. From `website/`, create the private bucket once with `npx --no-install wrangler r2 bucket create tarty-updates` and deploy with `npm run deploy`. This makes the download routes public even if GitHub is private. The Worker serves `/appcast.xml` byte-for-byte and allows only Tarty installers at `/updates/`. The `/download/release` and `/download/beta` routes select the newest build in each channel. A new deployment returns 404 until an update is published.

## Publish

Use a clean checkout of the reviewed tip of `origin/main` on the signing Mac. Check GitHub write access and the Worker deployment first. Keep private release credentials off ordinary CI runners.

| Task | Effect |
| --- | --- |
| `mise beta` or `make beta` | Choose the next beta and **publish immediately** to GitHub Releases and R2. |
| `mise beta VERSION BUILD` | Prepare a beta such as `0.1.0-beta.1 2` without publishing. |
| `mise release VERSION BUILD` | Prepare a stable build without publishing. |
| `mise publish VERSION BUILD` | Verify the prepared commit, installer, appcast history and signatures, then publish and check the live download. |

For explicit preparation, commit notes at `docs/releases/VERSION.md`. Increase the build number across both channels. Keep `dist/releases/VERSION/work` for resuming a submission. The unqualified beta task generates notes when none exist. The update client enables automatic checks, verifies signed feeds and downloads, and respects the user's channel and installation choices.
