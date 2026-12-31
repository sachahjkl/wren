# Build Wren's native dependencies on Apple Silicon

Use the locked `native/Cargo.toml` workspace. Local iteration uses `quick`. The Apple Silicon package workflow
selects `release` before generating the engine image. The final link requires the matching release archive.
Use the same archive for the engine, Finder test and installed app to rule out differences between native builds.
The explicit `aarch64-apple-darwin` target
selects Metal in wgpu and ARM64 in Wasmtime, even when the host shell runs under translation. Copy the completed
archive from Cargo's target/profile directory to `build/native/darwin-arm64/libwren_native.a`. The stamp records
the target, deployment floor, profile, features and input contents. Keep the workspace and cache away from
Linux's native output. Use the Trame macOS 13.0 floor for Rust, native build scripts, Formula objects and the link.

Wren owns the only Rust archive at link time. It includes Wasmtime, WebGL and Trame's `text` crate.
Enable Trame's native text backend with `FONT_BACKEND=native` and `FONT_NATIVE_LINK=false` in browser builds.
Select the Darwin archive in each Formula binding. Wren's Rust bindings use
`build/native/darwin-arm64/libwren_native.a`. The HTML, encoding and URL bindings use
`build/lexbor/darwin-arm64/liblexbor.a`. Compile Formula objects and link each Mach-O archive once with clang.
Formula's standalone executable writer does not load static archives.
The native link adds AudioToolbox, AudioUnit and CoreAudio (cpal), Security (trust store) and
SystemConfiguration (system proxy) to Trame's SDK frameworks.
Trame already links Metal, QuartzCore, Foundation, CoreFoundation, Objective-C and iconv.

`wrentool build js` uses the same Odin guest and snapshot generator as Linux. Odin and `wasm-ld` produce a
`freestanding_wasm32` reactor regardless of the host. The ARM64 `jsengine` runs it with the same Wasmtime that
Wren links. It writes the pre-initialized image, compressed fallback and Darwin machine code. A Darwin stamp
also identifies the host target and the Rust archive's input stamp. The default `build/js` path is the browser's
embedding path. Use `-out:<folder>` to keep independent outputs. Do not share that folder between concurrent builds.
The workflow caches only Cargo output. Generate the snapshot and machine code on the Mac that builds the browser.

After preparing the tool, native archive, Lexbor and JavaScript image, build the browser and the scenario runner
from the same ARM64 Formula and SDK link plan. Use the prepared image in both executables.
Use the [shared E2E defines](e2e-darwin.md) for the scenario runner.
Keep Trame's Rust linkage off because Wren carries its text backend. Preserve Wasmtime's executable symbol
visibility on the native link and reserve the main stack before startup. The link leaves the GPU child
entry point in the browser executable; it does not change the process boundary.

Build the Formula unit test packages as separate executables. Use the standard Formula test harness for these
packages and the existing `-tests:<names>` runner for scenarios. Leave archive linkage off for the build tools.
Use one package plan for `build tests` and `test darwin`. The plan records each package's archive requirements,
Formula name filters and expected counts. The command checks each child's exit status and exact harness summary.
Formula can return success when a filter matches no tests, so an exit code alone is insufficient.

Run the arena frame cycle and the heap alignment and resize tests with and without allocation tracking.
Both use poisoned memory. Exercise the diagnostic text in both modes and the private child log in its own test process.
Keep the Setup profile test separate so no earlier browser loop can mark its thread as an interface thread.

Run each filter in its own temporary directory under `build/`, with a private home and temporary path.
Expose the checked-in media fixtures at their expected relative path inside that directory.
The demuxer tests load those files from disk rather than embedding them in their executable.
Keep both output streams so a failed child reports its diagnostics. Bound each child independently so one hang
cannot prevent the other filters from running. The browser selections use synthetic or offscreen window state;
Finder copy negotiation uses an injected drop. Tests that require a real window or measure the host stay opt-in.
Rust tests, packaging and the E2E scenario have separate entry points.

## Guest linker and cold Cargo build

The JavaScript engine and demo guests share a linker lookup. Prefer the regular file under Odin's
`bin` directory. The macOS ARM64 Odin 2026-11a archive omits `wasm-ld`, so verify the LLVM command
on the inherited PATH with `--version` before using it. The guest target stays `freestanding_wasm32`.
Stage the demo site from Git's NUL-delimited list so paths with spaces stay intact and local fixtures stay out.

A cold debug or quick Wasmtime Cargo build can exceed the Darwin build helper's ten-minute default.
Give the native Cargo build 45 minutes on Darwin so process cleanup can finish before the 50-minute CI
step limit. Keep the default for other tool commands and leave Linux and Windows Cargo limits unchanged.

## CI inputs and commands

Use an Apple Silicon runner, the pinned Formula from Trame, Rust 1.99.1 with the `aarch64-apple-darwin` target,
and the pinned `dev-2026-11a` Odin for macOS ARM64. Provide `wasm-ld` from LLVM lld if Odin does not ship it.
Select Xcode with the macOS SDK and libclang for the CoreAudio bindings. Provide CMake for the bundled Opus.
Set the CMake policy floor to 3.5 for the locked audiopus_sys sources. Disable pkg-config discovery
for Opus to keep the Cargo archive independent of libraries installed on the runner.

Bootstrap and prepare the tool and archives from the repository root:

```sh
mkdir -p build
formula build src/tools/wrentool --target darwin --os-minimum 13.0 --emit obj \
  --collection wb=src --collection trame=ext/trame/src --collection vendor=ext/trame/vendor \
  -o build/wrentool.o
clang -arch arm64 -mmacosx-version-min=13.0 build/wrentool.o -o build/wrentool \
  -framework AppKit -framework CoreFoundation -framework CoreGraphics -framework Network \
  -framework QuartzCore -lobjc
build/wrentool build tool
build/wrentool build native
build/wrentool build lexbor
build/wrentool build js
```

The native and Lexbor builds can run independently. The JavaScript build needs the Rust archive.
Verify the archives with `lipo -verify_arch arm64`. Keep `wren_js.wasm`, `wren_js.wasmz` and `wren_js.code`
together for embedding. Keep `wren_js_raw.wasm` and `wren_js_named.wasm` for audits. Include the licences of
Wasmtime, Lexbor, Trame and the JavaScript engine with the other browser licences. The browser embeds
the Wasmtime licence directly from `native/wasmtime_capi/LICENSE`. Keep the source assets available when the
browser compiles, including `assets/icons`, `assets/dev/icons` and the toolkit's font resources.
The app bundle and its icon belong to the browser's packaging step.

The snapshot tool needs the Darwin implementations of the JavaScript time zone callbacks
(`src/js`) and Wasmtime's cached stack limit (`src/wasm`). Without those implementations the guest can
link, but Formula stops before it can build the host tool that writes the final image.

After the preparations, run these commands from the repository root:

```sh
build/wrentool build browser
build/wrentool build e2e
build/wrentool build tests
```

The browser is `build/wren`. Run the selected Formula unit tests on the Apple Silicon runner:

```sh
build/wrentool test darwin
```

The command prints the packages, filters and counts. The plan retains the 20 original tests and adds Darwin link
plans, JavaScript clock rules, file directories, IndexedDB writes, Vault pipes and browser chrome. It also checks
the runner's exact-summary contract and synthetic external file drops onto pages and file inputs.

Run the headless text decoration scenario separately from the repository root:

```sh
build/e2e_test -tests:each_style_of_a_line_is_drawn_as_it_says
```

Expect `PASS 1 FAIL 0 TOTAL 1`. The scenario loads a local scripted page and a web font.
It checks underline geometry and offset in the offscreen capture.
