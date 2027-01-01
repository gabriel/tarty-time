# Mac releases

TartyTime uses Project Kit's managed XcodeGen workflow. `release.toml` holds the public release configuration. Project Kit and the CI caller use the same Git revision. Change the revision and archive SHA-256 together. Review the [Project Kit release guide](https://github.com/gabriel/project-kit/blob/e814ec8a26997a045cfe037f21aceac5457c10d9/docs/mac-releases.md) before upgrading.

## Signing Mac

Use an Apple silicon Mac with Xcode, mise, librsvg, Node/npm and GitHub CLI. Trust the reviewed `mise.toml` and run `mise install`. Credentials stay on the Mac, outside the checkout and GitHub Actions.

- Developer ID Application and the `REL` notarization profile use the same team Keychain as Hancho.
- The Ed25519 account `tarty` is unique to TartyTime. Restore its existing key from a secure backup if needed. Replacing it would interrupt updates for installed copies.
- On a newly provisioned Mac run `mise check-release-credentials --enable` once. Project Kit checks all three credentials before creating the app-specific `tarty-enabled` marker in `~/Library/Application Support/Fritz Release`. Repeat `mise check-release-credentials` to check the active setup.

## Test without publishing

From a clean local commit run the following to notarize two test installers and extend the first signed feed.

```sh
mise trial-release 0.1.0-beta.1 2
mise trial-release 0.1.0 3 --previous dist/trials/0.1.0-beta.1/appcast.xml
```

Project Kit submits the app and disk image to Apple and verifies the stapled results with Gatekeeper. Inspect each installer, checksum, signed feed and working files under `dist/trials/VERSION`. Repeating a command from the same commit resumes that trial. Trials cannot be published with `mise publish` and do not reserve production versions.

Signing uses Xcode's locked packages in `.build/distribution`. Project Kit adds the version, shared bundle identifier `dev.fritz.Tarty`, channel, public key and signed-feed policy to the staged copy. `scripts/notices.sh` adds app-specific licenses. Ordinary SwiftDepot builds and `mise beta-local` need no secrets and never receive a feed.

## Website and updates

The [TartyTime website](https://tartytime.gabrielh-612.workers.dev/) runs on Cloudflare Workers. Only `website/public/` is bundled as static assets. An R2 binding named `UPDATES` points to the private `tartytime-updates` bucket. The public website and downloads work independently of GitHub repository visibility. Keep Worker preview URLs off.

To test the site and Worker without changing production, run

```sh
npm --prefix website ci --ignore-scripts
npm --prefix website run build
```

Sign in to Wrangler and run `npm --prefix website run deploy` to publish a site change. Project Kit can also deploy the site after uploading a release if you set `TARTYTIME_DEPLOY_SITE=1` on the publish command. Regular releases only need new R2 objects. The page uses a HEAD request to show the current beta version and size.

The Worker serves `/appcast.xml` byte-for-byte. It exposes only versioned TartyTime disk images under `/updates/`. The `/download/release` and `/download/beta` routes select the newest build in each channel and return 404 for an empty channel. `/download` prefers stable builds and falls back to the beta. The homepage links directly to the beta channel.

### Verify the public download

After deploying the Worker, Project Kit retries a missing public feed up to five times. A response with different bytes still fails immediately. If verification is interrupted after publication, recheck the latest version on a Mac with its trusted `dist/releases/VERSION` directory.

```sh
mise verify-download 0.1.0-beta.1
```

This compares the public feed, final download URL and disk image checksum against the prepared release. It needs no credentials and performs no uploads. Use the most recent version because every publication changes the signed feed.

### Adding a custom domain

Keep the existing Workers URL serving the original feed and versioned downloads. Installed copies have this URL in their signed app bundles, and existing signed feeds reference the original installer URLs. Add the domain to the same Worker, keep `workers_dev` on, and change the homepage canonical URL, social links, README, and repository homepage. Leave `release.toml` and the Worker's `ORIGIN` on the same update origin. On a custom domain the download redirect remains relative to the site being visited.

## Publish

Use a clean checkout of the reviewed tip of `origin/main` on the signing Mac. Check GitHub write access and the Worker deployment first. Keep private release credentials off ordinary CI runners.

| Task | Effect |
| --- | --- |
| `mise beta` or `make beta` | Choose the next beta and **publish immediately** to GitHub Releases and R2. |
| `mise beta VERSION BUILD` | Prepare a beta such as `0.1.0-beta.1 4` without publishing. |
| `mise release VERSION BUILD` | Prepare a stable build without publishing. |
| `mise publish VERSION BUILD` | Verify the prepared commit, installer, appcast history and signatures, then publish and check the live download. |

For explicit preparation, commit notes at `docs/releases/VERSION.md`. Increase the build number across both channels. Keep `dist/releases/VERSION/work` for resuming a submission. The unqualified beta task generates notes when none exist. The update client enables automatic checks, verifies signed feeds and downloads, and respects the user's channel and installation choices.
