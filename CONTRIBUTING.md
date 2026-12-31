# Contributing to Wren

## Build on Apple Silicon

Wren targets macOS 13 or later. The [Apple Silicon workflow](.github/workflows/darwin.yml) uses macOS 26.
The public disk image uses the release channel. It does not include OpenH264.
Wren [downloads OpenH264 from Cisco](docs/portability.md#h264-playback) only on request.
Use Xcode and the Formula compiler from the pinned Trame revision. Initialise the Git submodules.
Run these commands from the checkout:

```sh
export MACOSX_DEPLOYMENT_TARGET=13.0
export WREN_REPO="$PWD" WREN_TOOLKIT=ext/trame
mkdir -p build
formula build src/tools/wrentool --target darwin --os-minimum "$MACOSX_DEPLOYMENT_TARGET" --emit obj \
  --collection wb=src --collection trame=ext/trame/src --collection vendor=ext/trame/vendor \
  -o build/wrentool.o
clang -arch arm64 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" build/wrentool.o \
  -framework AppKit -framework CoreFoundation -framework CoreGraphics -framework CoreServices \
  -framework Network -framework QuartzCore -lobjc -o build/wrentool
./build/wrentool --version
./build/wrentool check-darwin
./build/wrentool build tool
```

For the browser, install CMake, Rust 1.99.1 with the `aarch64-apple-darwin` target, Odin `dev-2026-11a` and LLVM 20 `wasm-ld`.
The Apple Silicon Odin archive omits `wasm-ld`. Put both `odin` and `wasm-ld` on `PATH`.
Build the libraries before the JavaScript image. Wasmtime generates the machine code on the Mac that builds the image.

```sh
export RUSTUP_TOOLCHAIN=1.99.1
export LIBCLANG_PATH="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib"
./build/wrentool build lexbor
./build/wrentool build native
./build/wrentool build js
./build/wrentool build browser
./build/wren --version
```

For a public disk image, use `./build/wrentool build native -release` before `build js`.
Use `build browser` for the private Finder test. Trame then runs `build release` with the prepared libraries.
The installed app must print the release version, Git revision and `build: release`. Its home page uses the amber logo.

Run the unit tests and the local browser scenarios on a Mac with Metal:

```sh
./build/wrentool build tests
./build/wrentool test darwin
./build/wrentool build e2e
export WREN_NETWORK_LOOPBACK_ONLY=1 WREN_AUDIO_OUTPUT=null
./build/e2e_test -tests:each_style_of_a_line_is_drawn_as_it_says
./build/e2e_test -tests:vp9_video_reaches_page_pixels,av1_video_reaches_page_pixels,h264_video_reaches_page_pixels
WREN_WEBGL_TEST_GPU=1 ./build/e2e_test -tests:webgl_dedicated_worker_readback
WREN_WEBGL_TEST_GPU=1 ./build/e2e_test -tests:webgl_idle_exit_over_json
./build/e2e_test -tests:darwin_profile_handoff
```

The audio tests use a clock without a physical output device. Test CoreAudio playback separately.
The video scenarios check pixels in page captures before and after a seek.
The H.264 scenario also needs VideoToolbox. The unit tests check H.264 and HEVC output before Metal converts it.
The WebGL scenarios read a pixel in a JavaScript worker and check the GPU child exit in memory and through JSON.
The profile scenario verifies document order across a second launch and a restart.
On a private desktop, use `./build/wrentool test darwin -Ui` to include the AppKit focus and window order test.
This test opens and activates browser and console windows.

The workflow stages local demos with `wrentool build demos`. It checks cold and warm Finder opens in a private debug bundle.
The package action then runs `wrentool build release` to replace the executable.
The ad hoc signed disk image uses the release channel without a debugging server or an embedded licence.
`finder.png` shows the second test document. `window.png` shows the installed application.
If the suite passes, download `wren-darwin-arm64`. If a test fails on `master`, check the failed step first.
The workflow keeps `wren-darwin-arm64-failed-checks` for one day if the installed app passes all installation checks.
Use that image only to reproduce the failure. Both artifacts contain `Wren.dmg`.

## Before a pull request

- Build with `build.bat` (it builds with `-vet`), and `build.bat profile` for the profiling build.
- Run `odin run src/tools/test_all -collection:wb=src -collection:toolkit=ext/trame/src -keep-executable -out:build/test_all.exe -- -Quick` (then `build\test_all.exe -Quick`): every step must say PASS, or CACHED (it passed with exactly these
  inputs; `-NoCache` runs everything). CI runs the same suite with `-CI` on `windows-2025` ([.github/workflows/ci.yml](.github/workflows/ci.yml)).
  While you work: `-Changed`, `-Only <pattern>`, `-Failed`. How the tests run and how to go fast: [docs/testing.md](docs/testing.md).
- Windows (`other`) and Linux CI run the native SVG unit tests with Cargo's `quick` profile.
  To select the same step, run `build\test_all.exe -CI -Group other -Only "native SVG tests"` on Windows.
  On Linux, run `./build/test_all -CI -Only "native SVG tests"` in the Nix development shell.
  For a direct Rust test from the repository root, run `cargo test --manifest-path native/Cargo.toml --locked -p wren_media --lib svg::`.
- Several runs at once on one machine (worktrees) are fine: `test_all` takes no lock. Each test program starts the test
  server in its own process, on a block of ports of its own, derived from the worktree's path ([docs/testing.md](docs/testing.md#the-test-server)); an Odin program that needs one calls `testserver.start()` (`wb:testserver`, `src/testenv`, guests: `examples/testports`), and steps run `-Jobs` at a time. Write test addresses with the default ports
  (`testenv.url("http://127.0.0.1:8765/x")`): they move with the block. Anything with a window runs on the desktop of its own
  that `src/tools/test_all` makes, or through `wrentool desktop <program> [arguments]`, so it takes no focus and no input from the person at the
  machine. No tool holds a lock: a measure (`wrentool bench ...`) is made on a machine nothing else loads.
- Tests are meant to be quick: a run prints, at its end, the slowest steps, and the job summary of a GitHub run has the same table.
  Wait for a condition, not for a delay (`wren ctl wait quiet | function`, a file that appears, a process that ends), with a
  limit; one Wren serves many scenarios, `wren ctl reset` between them ([docs/remote.md](docs/remote.md)); a step that mostly waits
  is `.Light` in `src/tools/test_all/steps.odin`; what several steps use is made once, by a step they need (`Step.needs`, `Step.makes`).
- A scenario runs in the test's process (`e2e.start`, [docs/testing.md](docs/testing.md)), and needs no new `build.bat`; start a process (`e2e.launch`) only when the check is about a process's life (crash, a
  second instance, `--policy` or a program planted in the working directory, `wren ctl stop`, `wren.com`, the channel, quit with a client connected).
  A step that needs the browser says so (`browser = true`, `.Browser` or `.Check_Browser` in `Step.needs`: built unless newer than its sources, one `build.bat` of a tree
  at a time). A capture of a playing page uses `--settle 0`
  (the next frame, not the third) and no more frames than the check needs: a frame costs 0.7 s on a runner. `build\test_steps.tsv` says how many processes each step started.
- Performance tests are opt-in: a test that asserts on a duration, a CPU time, a throughput, a latency or a count of frames in a
  window of time depends on the machine, and the CI runners are of unknown speed, so the CI never runs them (`-CI`, or the `CI`
  variable, wins over everything). Run them yourself with `build\test_all.exe -Perf` (or `WREN_PERF=1`;
  steps run one at a time so that they do not skew each other): they run with their strict bounds and print their measures; without
  it they say `perf: skipped, run with -Perf`. In Odin, `if base.perf_skip("what") { return }` (`src/base/perf.odin`). What stays in the CI is correctness (results, states, protocols, leaks,
  crashes) and waits with a generous time limit that only ends a failing run.
- UI end-to-end steps are opt-in too: a step that drives real windows and processes, or decodes heavy images under a time limit,
  needs a desktop and a machine of known speed; a shared runner failed them at random. Mark it `.Ui_Only` in `src/tools/test_all/steps.odin`: it runs
  with `build\test_all.exe -Ui` (or `WREN_UI_TESTS=1`), never on the CI (`-CI` or the `CI` variable win),
  and says `ui: skipped, run with -Ui` otherwise. The logic such a step checks keeps its unit tests, which the CI runs.
- Tests that fail at random: `.Flaky` in `src/tools/test_all/steps.odin` prints FLAKY and fails nothing, but it hides a real bug as well, so a step
  gets it only when the cause is known and outside our reach, with the reason in a comment on the step. No step has one now. To find
  the cause: run the program in a loop with CPU load beside it and several copies at once, each with a test server of its own, then
  read what the failure says (a `.Flaky` step prints its failing checks; a test program's whole output is in the step's log). What the
  marks of 2026-10 hid, as a guide to what to look for: a key or a file name several tests share (a scratch parent key deleted when it
  looked empty, a fixed folder under `TEMP` that the unit tests and their AddressSanitizer run both wrote), a handle closed twice under
  two names (the second close takes another thread's file), a wall clock against a machine's speed (a dialog's delay, a value read
  between two `wren ctl` calls, a timer of the system coarser than the time the test gives it), and in the product a limit that only
  shows under load (the engine looked at the slow-script flag every 10 000 calls, however long they took). Timing is to be measured
  within one step of the program, or not at all; a wait is on a condition, with a bound that only ends a failing run.
- A new web API starts in `api/<module>.widl`; `build.bat` regenerates the bindings, the SDK and the docs, and
  `test_all` fails when a generated file is out of date.
- A new preference is a `config.Def` in the package's `settings.odin`, registered with the others
  (`src/browser/settings.odin`); `src/browser/prefs_test.odin` checks it.
- Memory: unit tests fail on a leak or a bad free, end-to-end tools when anything is left once they have shut down
  (`testenv.mem_check`, after `host.blocking_settle`, `page.process_shutdown` and the destroys). Code that runs
  without an Odin context of its own (a thread, a C callback, a Wasm host call) starts from `base.process_context()`,
  memory shared between threads or kept by a cache comes from `base.process_allocator()`, never from
  `runtime.default_context()` / `runtime.heap_allocator()`: in the check builds those are the tracker. Data kept on
  purpose until the process ends comes from `base.permanent_allocator()`. A global map or list goes away with its
  last entry. `src\tools\endurance` shows what keeps growing while the browser runs. Arenas are `base.Arena`
  (`src/base/arena.odin`), not `core:mem/virtual`: the check builds poison what they free
  ([docs/testing.md](docs/testing.md#freed-memory-made-loud)).
- Comments say why, in English, as dense as the code around them. Commit messages are in English.
- **CHANGELOG: one fragment per change in [changelog.d/](changelog.d/README.md)**, never an edit of `CHANGELOG.md`
  (two branches that both edited `## [Unreleased]` conflicted at every merge):

  ```
  changelog.d/20261026-143000-storage-partitioning.md
  ---------------------------------------------------
  type: Added

  **Storage partitioning** (`storage.partitioned`): what a site stores while embedded in another site is kept per top-level site.
  ```

  `type` is `Added`, `Changed`, `Deprecated`, `Removed`, `Fixed` or `Security`; the text is the one entry, as it will read in the list (sub-items:
  indented `  - ` lines). `build\wrentool changelog -New -Type Added -Subject storage-partitioning -Text "..."`
  writes it; `wrentool changelog -Check` (CI and `test_all`) checks every fragment. A branch leaves `APP_VERSION` alone.
  Entries a branch from before still wrote under `## [Unreleased]` become fragments with `wrentool changelog -Migrate`
  (`-DefaultType Added`, `-Types '<line>=Fixed,...'` for the entries under no `### Type`).

## Toolchain versions

Odin is pinned to the `dev-2026-11a` release (`.github/actions/setup/action.yml`: tag and SHA-256 of the archive). To
move to another one, change both there and in the README, and build and test locally first. Wasmtime, NASM,
Lexbor, the Rust crates, webref's Web IDL, test262 and web-platform-tests are pinned in their scripts (test262 in the
toolkit's `toolbox.test262_fetch`, for its runner and Wren's), submodules, `native/Cargo.lock`, `native/js/webref/VERSION` and `wpt/MANIFEST.txt`. `src\tools\wpt` runs testharness tests,
and the reference tests of the folders that have them, counted apart ([docs/conformance.md](docs/conformance.md#reference-tests)).

## Making a release

1. Check that `vault.version` pins the [Vault helper](src/md/features/vault-helper-delivery.md) for Windows x64 and Linux x64.
   To change the pin, run `wrentool vault pin <version>`.
2. Write the highlights in `docs/releases/vX.Y.Z.md`.
3. Run `wrentool changelog -Assemble -Version X.Y.Z`.
   This moves the fragments from `changelog.d/` into `CHANGELOG.md` and sets `APP_VERSION` in `src/browser/about.fm`.
   Run `wrentool changelog -Check -Release X.Y.Z`.
   Rebuild Wren with the new version. Refresh the screenshots with `wrentool shots`.
4. Commit the release files, including the highlights and fragment deletions.
   Preview the notes with `wrentool notes -Tag vX.Y.Z -Ref HEAD`.
   The highlights precede the changelog section and the first-parent history since the previous version tag.
5. Push the commit to `master`. Wait for [CI](.github/workflows/ci.yml) to pass on that commit.
   Verify the packages with the [Windows](.github/workflows/windows-package.yml) and [Linux](.github/workflows/linux-package.yml) workflows.
   Compare both home page captures. Check the bold Wren title and the regular text in the search field and shortcuts.
   On Windows, check both SVG shutdown results and the diagram in the package artifacts.
6. Wait for the latest [Apple Silicon workflow](.github/workflows/darwin.yml) master push run for that commit to succeed.
   Review `finder.png`, `window.png` and `document.png` in its `wren-window` artifact. Check font rendering in the installed windows.
   Download `wren-darwin-arm64` from the same run and check the artifact digest. The archive must contain only `Wren.dmg`.
   Check the image and the installed app's version, architecture, licence files and signatures.
   If any check fails, stop before tagging.
7. Run `shasum -a 256 Wren.dmg` on the local image that passed review.
   Replace `...` with the 64 lowercase hexadecimal characters from that command.
   Create and push the signed tag from the reviewed commit:

   ```bat
   git tag -s vX.Y.Z -m "Wren X.Y.Z" -m "macOS-SHA256: ..."
   git push origin vX.Y.Z
   ```

The [release workflow](.github/workflows/release.yml) requires successful `master` CI for the tagged commit.
It checks the tag against `APP_VERSION` and verifies the assembled changelog.

- **Linux x64:** The [Linux workflow](.github/workflows/linux-package.yml) unpacks the archive on Ubuntu 24.04.
  It checks the release version, both executables and the Vault notices. It runs `wrentool smoke` on the extracted browser.
- **Apple Silicon:** Trame verifies the image from the latest Darwin master push run for the tagged commit.
  The workflow compares the image bytes with the digest in the signed tag. It signs and verifies the Mac update manifest
  before transferring the image, checksum, manifest and signature together.
- **Windows x64:** The workflow checks the Linux archive against the tag and checksum.
  It checks the disk image name, digest and checksum record after transfer. It uses the digest from the signed tag.
  It verifies the Mac update signature, version and image again with `wrentool update verify-dmg`.
  It builds the Windows executable and runs `remote_channel` and `remote_state` against it.
  It signs the Windows update manifest and verifies it with Wren's public key.
  It keeps the [crash report map](docs/crash-reports.md) in the `wren-X.Y.Z-symbols` artifact for 90 days.

After all three packages pass, the workflow creates one public release with ten files:

- `wren-X.Y.Z-linux-x64.tar.gz` and `SHA256SUMS-linux.txt`
- `wren-X.Y.Z-windows-x64.exe` and `SHA256SUMS.txt`
- `update-windows-x64.json` and `update-windows-x64.json.sig`
- `wren-X.Y.Z-macos-arm64.dmg` and `wren-X.Y.Z-macos-arm64.dmg.sha256`
- `update-macos-arm64.json` and `update-macos-arm64.json.sig`

After publication, compare the object from `git rev-parse refs/tags/vX.Y.Z` with the object from
`git ls-remote --tags --refs origin refs/tags/vX.Y.Z`. This repository has no active tag protection rules.
If the objects differ, stop before running Pages.
Before running Pages from `master`, verify all ten published files through their public URLs without authentication.
Pages keeps the previous site until its anonymous download checks pass.

If publication fails after tagging, leave the signed tag in place.
If the workflow needs a fix, push the fix to `master`. Wait for CI to pass.
To retry an unpublished release, run `gh workflow run release.yml --ref master -f tag=vX.Y.Z`.
The tag must point to the last commit that changed `CHANGELOG.md` on `master`.
The retry uses the tagged commit for all packages. If the Darwin run changed, repeat the image and capture checks before retrying.
If the image digest changed, prepare a new version and sign a new tag after review. Keep the old tag in place.
The workflow stops if a draft or release already exists for the tag.

To try the package locally: `build.bat release` then `build\wrentool package -AllowUnreleased` (output in
`build\dist`; without it, a release package needs the CHANGELOG assembled for its version); a development build (plain
`build.bat`) packages only with `-Dev`. An experimental build (`wrentool experimental`) takes its notes from the
fragments (`wrentool changelog -Assemble`).

## Tools

Everything the project runs besides the compiler is one Odin program, `src/tools/wrentool`. A fresh checkout builds it with
`odin build src/tools/wrentool -collection:wb=src -collection:toolkit=ext/trame/src -out:build/wrentool.exe` (`build.bat` builds its own and runs `wrentool build`); `build\wrentool help` lists the
commands, by family:

- build: `build [dev|quick|debug|profile|check|release|bench]`, the browser (`build help`: the variants and the environment). While a feature is written, `build quick` is the fastest to remake (buildwren_quick.exe, nothing optimised, the engine at `-o:minimal` in buildjs_quick: about 5 s after a change of the browser, 12 s more after one of the engine, against 18 s and 107 s for `dev`); it is never what a bench or a test measures, which `dev` and `release` are;
- deps: `deps`, `fetch wasmtime|wgpu|openh264|emoji`, `build lexbor|native`, `symbols`, `symbolize`, `crash-symbolize`;
- bench: `bench perf|shell|js|idle|webgl|blocker|sidebar|startup|cadence` (`bench help`): opt-in measures, never in the CI;
- capture, shots, compare: a page rendered headless to a PNG, the README's and the site's pictures, Wren against Edge;
- threadtime: whose work the window thread did in a load, from the files of `WREN_SPANS` (`waterfall -AfterMs n` gives the page the time to settle): by origin and class, up to the first contentful paint, the largest and settled; the frames begun and their own work by phase, their waits apart;
- replay: `record`, `run`, `lists`: a load served again from what a site served, seeded, to prove a change of a percent ([the bench](docs/testing.md#the-replay-bench));
- sweep: real pages visited headless as a person does (`-List tools/site_compare_list.txt`, `-Shard i -Shards n`, `-OneProcess`): crashes, hangs, unclean ends, the time of each step, in `build/sweep/summary_<shard>.tsv`;
- gen: `gen psl|idna|media-fixtures|video-fixtures|perf-media|rust-crates`; `logo [-Variant amber|dev|violet|amber-plain] [-Out folder] [-Single]` (the committed logos and icons, drawn by the toolkit's paint package);
- docs and checks: `docs` (the documentation site), `license`, `i18n`, `portability`, `engine rx-diff`, `changelog`;
- fuzz: `fuzz [-Target name|all] [-Seconds n] [-Iterations n] [-Seed n]`, `-Repro file`, `-Minimize file`: the parsers of untrusted input on mutated inputs, findings in `build/fuzz` ([docs/testing.md](docs/testing.md#fuzzing)); `test_all -Fuzz` runs every target on fixed inputs;
- the JavaScript engine is the toolkit's (`ext/trame/src/js`): its Unicode tables and its native test262 are
  toolkit commands. Run them from `ext/trame`: `odin run tools/tk -- gen_js_unicode` and `odin run tools/tk -- js_test262`;
- release helpers: `package`, `sign`, `winget`, `notes`, `experimental`, `smoke`, `crash-e2e`;
- `desktop <program> [arguments]`: a command on a Windows desktop of its own.

## Submodules

`ext/trame` follows tagged releases of [trame](https://github.com/sachahjkl/trame): a toolkit
commit must be pushed there (on `master`, with its tag) before `master` points to it here, or fresh clones cannot check
the submodule out. The flake takes the toolkit from an input pinned to the same commit (a flake fetched from GitHub has
no submodules): a bump sets the `trame` input's url in `flake.nix` to the new commit, then runs `nix flake lock`.
`test_all` checks that `flake.lock` and the submodule agree (`lint_flake.odin`).
