# The toolkit's standard pages in about:settings

about:settings is the toolkit's `prefs_page` (`src/browser/settings_page.odin`). After Wren's own pages it shows the
toolkit's standard pages, the same as in every program of the family. Wren had its own copy of four of them; each copy
is gone.

| Page | What Wren gives it | What it replaced in Wren |
|---|---|---|
| What's new (`Page_Options.changelog`) | `CHANGELOG.md` by `#load`; `changelog_register`; `changelog_after_update` once at start, whose click opens `about:settings#whats_new` | nothing in the browser: only the docs site had a changelog page, and it keeps its own (`src/tools/docsite`) |
| Licence (`Page_Options.licence`) | its store (`license_shell.odin`, [licence.md](licence.md)) | the HTML card (earlier work) |
| Installation (`Page_Options.install`) | `prefs_page.Install` with `setup_config`: Wren's identity, icons, choices and `setup_prepare` (`setup.odin`) | Wren's own state machine around `setup.Dialog`: the start's reading on the blocking pool, `setup.txt` in the profile, the cleanup of `.old` files |
| Updates (`Page_Options.updater`, under `update.auto` on the System page) | `prefs_page.Updates` with `wren_update.PRODUCT` and the repository `sachahjkl/wren` (`updates.odin`) | `update_check.odin` (GitHub's API, `update.txt`), `update_install.odin` (manifest, signature, download, placement), the Updates section and forms of about:wren, the `browser.update.*` preferences |
| Diagnostics (`Page_Options.diagnostics`) | a `prefs_page.Diagnostics_Source`: `App.r`, the window being built, its `Frame_Ring` | nothing: Wren had no such page |

## Decisions

- **Keep one settings page per window and one preference registry per profile.** Each page keeps its own search,
  category, fields, file choices and transfer jobs. Opening a category in another window cannot flush this page.
  At frame boundaries, read only the owner's selected tab. Changing the front window does not leave settings.
  Leave before draining the owner's replies when it no longer shows settings, or before closing that window.
  Leaving cancels pending file choices and remaining import rows, and commits pending fields.
  Destroy the page before its toolkit state. A profile save alone keeps the page open.
  The registry still rejects a transfer if a concurrent edit invalidates its generation.
  OpenH264 keeps its own application-wide job; any window on Media can show its result.
- **Do not build a window after the native pump accepts its close.** The close path decides whether to retire the
  window. If it refuses the close, the next frame can drain the original page's replies. The last close ends the loop.
- **Open the selected tab's address on selection.** Reapply its fragment when a different settings tab takes over,
  including after a move to another window. Keep the destination's page and leave a category chosen within the same tab alone.
- **Redraw visible settings on registry changes.** Apply edits through the registry from every entry point.
  Its effective-change observer wakes the settings windows even if a different window made the edit.
  A rejected edit or a write of an identical value and source does not wake them.
- **The answer of the offer is a preference** (`install.choice`), in `prefs.txt` with the others. `setup.txt` is gone,
  and nothing reads it: a profile that answered before is asked once more.
- **The reading of the install always runs at start**, offer or not (`install_offer(…, offer = false)`): the installed
  Windows copy deletes what a replacement left, and the updater learns which copy runs. On macOS, Trame's worker
  checks the running bundle directly. Automatic installation requires `update.auto`, off by default.
- **The modal opens in a build of the front window** (`Setup_State.asked`): `setup.open` needs the `ui.Views` of the
  window being built, and a command or a second start's `--setup` runs outside any build.
- **Setup has one owner.** Only that State collects worker results. If the owner closes while another browser
  window stays, the controller and its results move to the remaining State before the old State closes.
- **One restart path, `App.relaunch`.** The installed copy that Setup asks to open and the program an update put in
  place both start after `instance_release`: started earlier, they would find this Wren on the profile and hand over to
  it. Only an explicit restart after `Installed` copies the updater's path before shutdown. On macOS, Trame's
  `setup.launch` opens the installed bundle by its path. The update restart retains only explicit profile and policy
  paths and private mode. Resolve relative paths against the original working directory before LaunchServices changes it.
  Build the argument list from those options. Replaying the original arguments can reopen one-time URLs or expose credentials.
  Restore tabs through the profile's usual session settings. Private mode starts with a fresh temporary profile.
  The worker replaces the complete app without elevation. Never stage a single executable or change Gatekeeper settings.
- **Wren's own choices stay Wren's**: Add to PATH, Register as a browser, and Update by itself (where Wren updates
  itself). An install writes what was ticked into the preferences, as before.
- **Updates only in unlabelled Windows and Apple Silicon releases.** `UPDATES_SELF` is shared by the command registry,
  Setup, About, System preferences, and updater startup. The registry can be built before the updater starts, so its
  label cannot depend on the updater pointer. Linux releases have no `update-linux-x64.json` manifest. The updater
  treats a missing manifest as "up to date".
  Builds with the updater offer "Check for updates". Other builds offer "View latest release" and open the release page
  in a tab. Opening the page does not determine whether an update is available, so it needs no toast.
- **One product key for both platforms.** Under `releases/latest/download/`, Windows reads `update-windows-x64.json`.
  Apple Silicon reads `update-macos-arm64.json` for the reviewed disk image. Each manifest has its own signature.
- **Diagnostics without the toolkit's host.** Wren's loop is its own (`wb:host`). The page reads plain data; each window
  records its frames with `host.frame_add` after its present (`main.odin` `frame`).

## Refused

- **Keeping about:wren's update forms.** The settings say the state once; about:wren links to the pages.
- **A `host.Host` filled by Wren for the Diagnostics page.** The host holds the renderer by value; see the toolkit's
  `src/md/features/diagnostics.md`.
