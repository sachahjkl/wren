# Release libraries

Linux uses the same Nix outputs for the tests, the portable package and the installed browser.
One CI job populates cache.froment.software before the Linux jobs fan out. The Rust library
does not depend on the Odin sources. A JavaScript change must not repeat a fat-LTO build.
The portable package uses Formula from Nix for object files and the Ubuntu 24.04 system compiler for the final link.
This keeps the cache and sets the glibc floor to 2.39. The installed browser uses Nix runtime paths.
Check both packaged executables with the Ubuntu loader, then run the browser smoke test under Xvfb without Nix runtime libraries.

Windows needs MSVC archives. GitHub lets a tag read the default branch's cache but not another tag's cache.
The normal tests need the quick profile. Build the release profile on master
when its inputs change so shipping tags can reuse it without slowing down those tests.

Use the same setup action as the release. Its Rust version, profile and native stamp
select the library. Path filters only control when to warm the cache. If a tag misses,
the release still builds the exact library it needs.

The manual Windows package check uses the same release profile as a tag. It runs only on master.
Label the executable with the preview run number. The label also prevents the packager from
writing a release update manifest. Capture `about:home` from a temporary copy of the packaged executable.
On a runner without a GPU, system WARP can lack Shader Model 6.9. Put the pinned WARP and its licence beside
the copy after Trame verifies the runtime from setup. The capture checks the copy against the package checksum.
The executable carries its own Agility SDK. Keep test files out of the package and remove them after capture.
Check for the laid-out home search field in the same browser session as the capture.
Keep the executable, checksum and capture as artifacts on success.
If the capture check fails, keep the executable, checksum and startup phase timings for one day.
The pipe can accept connections before the browser loop runs. Keep only known phase lines and fixed startup
error markers. Map known renderer messages to fixed classes. Keep the driver's text out of the artifact.
The job has read access, no signing key and no publication step. Only a release tag can publish
an automatic update. The Linux package workflow already supports a manual run.

On macOS, Formula and Apple Clang build for ARM64, even if a translated shell starts the build.
Use Trame's SDK floor for both the Lexbor objects and the final link. The existing POSIX Lexbor port
includes Wren's shims and URL patches. Keep its Mach-O archive away from the ELF and COFF archives.

Plan Wren's Rust archive for Cargo's explicit `aarch64-apple-darwin` target. Use that triple to find the
Cargo output and to identify the inputs to the archive. The browser build consumes the prepared Rust archive,
including the separate WebGL process. The archive carries Trame's text library. Linking a second Rust static
library from Trame duplicates the Rust runtime.
