# Wren

A web browser in Formula (`.fm`) where WebAssembly is the only execution engine: the JavaScript engine (`native/js/odin`)
is Odin compiled to Wasm, run by Wasmtime. The UI comes from Trame (`ext/trame`, imported as `trame:` and
`vendor:`). Releases target Apple Silicon (macOS 13 or later), Linux x64 (Wayland, X11) and Windows x64.
See [docs/portability.md](docs/portability.md).

Read first: [docs/architecture.md](docs/architecture.md) (design rules, security model),
[CONTRIBUTING.md](CONTRIBUTING.md) (workflow, tools, releases), [docs/testing.md](docs/testing.md).

## Build and test

Apple Silicon: follow [Build on Apple Silicon](CONTRIBUTING.md#build-on-apple-silicon).
Build the native archive and JavaScript image on macOS. Run `./build/wrentool test darwin` after `./build/wrentool build tests`.

Windows:

- `build.bat` builds `build\wrentool.exe` with `formula build --emit obj --target windows` and `lld-link`, then builds
  the browser. `build.bat quick` is the fastest rebuild while you write code.
- `build\test_all.exe -Quick` runs the tests. Use `-Changed`, `-Only <pattern>`, or `-Failed` while you work.

Linux (`nix develop` first):

- `./build.sh deps` fetches and builds the native libraries and the JavaScript engine image.
- Type-check one package with `formula check --collection wb=src --collection trame=ext/trame/src --collection vendor=ext/trame/vendor <package>`
  (add `--target windows` to cross-check Windows code).
- Build `test_all` with `formula build --emit obj --collection wb=src --collection trame=ext/trame/src --collection vendor=ext/trame/vendor src/tools/test_all -o build/test_all.o && cc -no-pie build/test_all.o -lm -ldl -lpthread -o build/test_all && rm -f build/test_all.o`,
  then run `./build/test_all` to run `formula check` for Linux and the unit tests of every portable package.
- `./build.sh` links `build/wren`. `./build.sh check` links the build that tracks memory.

`build.bat` and `./build.sh` are shortcuts of `wrentool build`: the same variants on both systems.
- Run the browser with a 64 MiB stack: `ulimit -s 65536`.

While you iterate (a bug, a try, a check of a page), build `quick`, never `dev` or `release`:

- `./build.sh quick` (Windows: `build.bat quick`) makes `build/wren_quick`: no optimisation, the JavaScript engine at
  `-o:minimal`. It takes about 5 s after a change of the browser and 12 s more after a change of the engine. `dev`
  takes 18 s and 107 s.
- Use `dev` or `release` only to measure speed or to check what ships.

Drive a test Wren headless, so that no window opens on the user's desktop:
`wren ctl start --headless` or `wren ctl run --headless`. On Linux, `ctl start` is headless by default.

All other project commands are in `wrentool` (`src/tools/wrentool`, `build/wrentool help`).

## Key prompts

Apply these to every task, before you write code:

- "Exercise abstract thinking when considering this task."
- "Reduce this problem to its irreducible constraints and rebuild it from zero."
- "What would a principal architect immediately rewrite before even starting this?"
- "Design the single test that breaks this design on day one."
- "What higher-level abstraction would make this entire problem disappear?"
- "Find all of the implicit state machines in my app."

## Rules

- Platform code goes in files with a system suffix: `*_windows.fm`, `*_linux.fm`, `*_unix.fm`, `*_other.fm`.
  A test for one system only is `*_test_windows.fm` or `*_windows_test.fm`. Use the shared helpers in `docs/portability.md`.
- A new web API starts in `api/<module>.widl`. The build regenerates the bindings, the SDK and the docs.
  Do not edit generated files.
- A new preference is a `config.Def` in the package's `settings.fm`, registered in `src/browser/settings.fm`.
- Memory: code without its own Formula context starts from `base.process_context()`. Shared or cached memory comes from
  `base.process_allocator()`. Never use `runtime.default_context()` or `runtime.heap_allocator()`. Arenas are
  `base.Arena`. Tests fail on a leak.
- Tests wait for a condition with a bound, never for a fixed delay. Tests that measure time are opt-in (`-Perf`).
  Tests that drive real windows are opt-in (`.Ui_Only`, `-Ui`).
- Comments and commit messages are in English. Comments say why.
- `ext/trame` (Trame) points only to tagged commits that are pushed to its own repository.

## Changelog

- Each change that a user can see is one fragment in `changelog.d/`, in the same commit as the change.
  `changelog.d/README.md` gives the format. Never edit `CHANGELOG.md` or `APP_VERSION`: the release writes them.
- `wrentool changelog -Check` checks the fragments and `CHANGELOG.md`.

## Intent

- The intent of Wren's modules and features is in `src/md` (<https://srcmd.org>). Read `src/md/README.md` first.
- Change the intent first, then the code and the tests, in the same commit. A new design goes in `src/md`, with its
  line in the file index. The designs written before `src/md` are in `docs/`.

## Roadmap

- `ROADMAP.md` at the root holds Wren's planned work: `# Roadmap`, then `## Now`, `## Next` and `## Later`, each a
  list. No dates, no front matter, plain Markdown.
- Each entry starts with a short bold summary, then one or two sentences on what it gives the user. Link the design
  when one exists.
- A work that touches several programs goes in Trame's roadmap (`ext/trame/ROADMAP.md`), not here.
- When a work is done, remove its entry in the same commit as its changelog fragment.
- `wrentool changelog -Check` checks its form (Trame's `changelog.roadmap_errors`), with the changelog.
