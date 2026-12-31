# Run local page scenarios on Apple Silicon

The scenario runner calls the browser directly. On Darwin, sample the main thread's stack before any Wasm call.
The executable reserves the stack at link time. A Linux re-exec cannot establish this reservation on Darwin.

Use the same E2E defines as `test_all` for tracking allocations, poisoning memory and embedding the prepared
JavaScript machine code. The runner executes one scenario at a time through its own main procedure.
Keep Trame's separate Rust text linkage off: Wren's native archive supplies the text backend.
Keep the Direct3D and AccessKit defines on Windows. Trame's AccessKit adapter is Windows-only, and Wren's
Darwin archive has no AccessKit feature.

The child diagnostics and web test host use the same environment setup as the scenario runner.
Both need Lexbor for URL parsing and the native archive for the GPU process role.
Run the failure-reporting fixture separately. A passing page never allocates a failure message.

Run the embedder stack test on a thread outside Wren's thread entry point. The browser's own
startup can otherwise hide a missing stack sample in an external event loop.
Check the media clock, the first packet of each track and the store's ownership rules in isolation.
The browser scenarios then check the pixels produced by the whole playback path.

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

## Check the video plane in a page capture

Stage a shipped clip and a local page in a private fixture directory. Use a muted video at its coded size with an
opaque border. Do not select the software rasterizer: exercise the platform's normal offscreen compositor.
Read two paused pictures, at the start and after a seek, with real playback progress between them.
A video frame callback identifies the picture available for presentation. Only the page capture proves that
the compositor drew it. The capture must include the border and the background as well as the video pixels.
Use RGB references from FFmpeg for the same clip, positions and times. Include samples that change between the
pictures so a stale texture cannot pass. Keep the references in the test so the runner needs no external decoder.
Select these scenarios explicitly by test name. A missing decoder, missing picture or incorrect capture fails
the selected scenario. Register the H.264 check only on Darwin, where it exercises the native decoder.

Run the portable MediaSource playback scenario in a separate process from the video captures. Select it
explicitly and run the web harness leak check last in that process.

## Build variants on macOS

The private Finder check runs the debug browser. Build the browser again before packaging the development DMG.
The packaged browser uses Formula optimisation without debug controls and stays on the development channel.
Both builds use the prepared JavaScript image and the quick Rust archive, with native text, Lexbor and a 64 MiB stack.
Keep both Trame debug controls off in the DMG. Reject extra Formula and linker flags so they cannot change
the debug controls, channel, native text or stack reservation. Reject requests for DirectWrite or Tracy.
Reject embedded licences and development-key overrides. The development channel keeps its usual behaviour
when reading licences supplied by the user.
Keep both memory diagnostics in the scenario runner. Keep the existing package test profile separate.

An installed development image can help reproduce a failed scenario on a second Mac. On master, let packaging
run after the browser and its resources build, even if a test fails. Never ignore a failing test or change its result.
Require the same bundle, Finder, installed window, pixel and exit checks for every image.
Only a successful suite can publish `wren-darwin-arm64`. Keep an image from a failed suite under a distinct name
for one day. A cancellation or a failed installation leaves no downloadable image.

## Check the installed home wordmark

Use the search row and the logo to locate the accent-coloured W. Read a band clear of the separate logo image.
Require four distinct accent runs on one row, each at least three logical pixels wide. This is the width of
the original solid-colour probe at 1x. Count full-resolution runs with the existing colour tolerance so
the scan allows edge antialiasing and does not depend on the logical-pixel grid.
One row is sufficient: the fallback's thin strokes do not meet the width threshold on any row.
The installed capture checks the shape and weight. The native font test checks the face.
