# Updates

Unlabelled releases for Windows and Apple Silicon can install an update signed by Froment Software. Select **Check for updates** to check
for a newer version. See the update state under **Update by itself** on the System page in about:settings. Select **Check now**
to check again, **Install** when an update is available, or **Restart now** after installation.
The status bar shows the same offer.

## How it works

1. **Check.** Wren reads the platform manifest and its `.sig` from `https://github.com/sachahjkl/wren/releases/latest/download/`.
   Windows uses `update-windows-x64.json`. Apple Silicon uses `update-macos-arm64.json`.
   Wren verifies the Ed25519 signature with its built-in key and requires a newer version for this platform.
2. **Install.** Wren checks the download size and SHA-256 against the signed manifest.
   On Windows, Wren writes and verifies the new executable before replacing the old one.
   On macOS, Wren verifies the disk image and replaces the complete installed app without requesting administrator rights.
   Gatekeeper settings stay unchanged.
3. **Restart.** Select **Restart now** or open Wren later. Wren saves and releases the profile before it starts the new version.
   On macOS, it opens the installed app with the same explicit profile and policy. Wren uses the profile's session
   settings to restore tabs. Private mode starts with a fresh session. On Windows, the new version removes `wren.exe.old`.
   If a final profile write fails or the shutdown deadline expires before launch, open the installed app again.

With **Update by itself** on (`update.auto`, off by default), the installed copy checks a while after the start, then
once a day, and installs what it finds. A portable Windows copy checks only when you ask.

## Limits

- On Linux and in development or labelled builds, **View latest release** opens the GitHub release page in a
  tab. Wren does not check for a newer version or start a download. These builds do not offer **Update by itself**.
- Update the Nix package through Nix. The Linux release is a tar.gz.
- The update key is not the license key. A leaked license key cannot sign an update.

## Another folder of releases

`update.base_url` (about:settings, System, Advanced) names a folder with the platform manifest, its `.sig` and
the executable or disk image. Wren verifies the same signature on a mirror.

## For maintainers

- Trame checks and installs updates through `prefs_page.Updates` and `update.Updater`. See `ext/trame/docs/update.md`.
  Wren sets the repository in `src/browser/updates.fm` and the product identity in `src/update/product.fm`.
  See `src/md/features/settings-pages.md` for the choice of builds that use the updater.
- The private key is `UPDATE_SIGNING_KEY` in `secrets/production.yaml` and the GitHub secret `WREN_UPDATE_SIGNING_KEY`.
  The public key is `PRODUCT.public_key` in `src/update/product.fm`.
- `wrentool update keygen`, `pubkey`, `manifest`, `sign`, `verify`. The release workflow runs
  `wrentool package -RequireUpdateManifest` and publishes both files with the Windows program.
- For Apple Silicon, `wrentool update manifest-dmg <image> <version> - <manifest>` signs the reviewed image's manifest.
  Run `wrentool update verify-dmg <manifest> <image> <version> -` without the private key.
  The dash selects Wren's only feed. See [release publication](../src/md/infrastructure/release-publication.md).
