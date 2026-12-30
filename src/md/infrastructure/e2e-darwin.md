# Run local page scenarios on Apple Silicon

The scenario runner calls the browser directly. On Darwin, sample the main thread's stack before any Wasm call.
The executable reserves the stack at link time. A Linux re-exec cannot establish this reservation on Darwin.

Use the same E2E defines as `test_all` for tracking allocations, poisoning memory and embedding the prepared
JavaScript machine code. The runner executes one scenario at a time through its own main procedure.
Keep Trame's separate Rust text linkage off: Wren's native archive supplies the text backend.
Keep the Direct3D and AccessKit defines on Windows. Trame's AccessKit adapter is Windows-only, and Wren's
Darwin archive has no AccessKit feature.

Create each fixture directory and profile atomically under the temporary root. The test driver lends its inputs
to the fixture worker between loop turns. The browser closes before its profile is removed. An empty temporary
root must never turn a fixture path into a root-level path.

The text decoration scenario stages a local HTML page and the repository's Roboto font before it starts a browser.
Use the normal offscreen Metal device on Darwin. Trame rasterizes into its offscreen buffer on the CPU.
Font readiness marks the end of loading, including failed loads. Compare the decorated text's width with
the same text in its explicit fallback font to verify that layout used the local face. Check glyph ink
in the decorated text's box to verify that the capture contains text as well as underlines.
The test checks solid, double, dotted and wavy underlines at unit scale and verifies the requested offset.
It checks the named highlight in the script's registry and confirms that the highlight draws a short wave.
These checks use one offscreen capture. They do not compare backends or check the onscreen drawable.
Do not start the test server for this scenario.

Check CSS effects in the headless browser at unit scale. Inspect the Trame commands with the effect cache off.
Sample pixels on both sides of the mask, the projected card and the blurred edge.
Remove the mask, perspective and blur on the same page for the control capture.
Keep the rotation so that the test distinguishes perspective from an orthographic projection.

After a scenario fails, keep only the private child diagnostics and the scenario logs from the isolated Mac runner.
The page and WebGL scenarios run in the test process. A trap there leaves no child to report the failure.
Never archive the profile, the machine's crash reports or the whole temporary directory.

## Build variants on macOS

The private Finder check runs the debug browser. Build the browser again before packaging the development DMG.
The packaged browser uses Formula optimisation without debug controls and stays on the development channel.
Both builds use the prepared JavaScript image and the quick Rust archive, with native text, Lexbor and a 64 MiB stack.
Keep both Trame debug controls off in the DMG. Reject extra Formula and linker flags so they cannot change
the debug controls, channel, native text or stack reservation. Reject requests for DirectWrite or Tracy.
Reject embedded licences and development-key overrides. The development channel keeps its usual behaviour
when reading licences supplied by the user.
Keep both memory diagnostics in the scenario runner. Keep the existing package test profile separate.
