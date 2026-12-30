# Apple Silicon build checks

The compiler and its standard library come from the same Trame lock. The Linux job produces that pair.
The macOS job builds both project tools with it. Wren has a separate tool layout and carries Trame's text
library in its own Rust archive, so it must run its own build plan before using Trame's package action.

Check every Darwin executable at the same point, after the linker returns. Trame checks the ARM64 slice,
the deployment target, the system library paths and the ad hoc signature. This includes the snapshot tool,
the scenario runner and every test program, even when a test selection never reaches a native call.

Run the WebGL transport and pixel tests independently of the browser build. A GPU child can fail before
there is a browser window. The transport tests use no device. The pixel tests require Metal and read back
the results through the same child protocol. A missing test or adapter fails this check.
Each pixel test owns its GPU process. After the last context closes, that process must exit with status zero.
An independent test stalls a reader to verify that forced termination fails this check.

Wren's host watchdog uses exit status 124, the same status as the Trame shutdown deadline.
The deadline can expire while profile writes are still pending. Reserve status zero for a normal exit.
Test the real watchdog in a headless copy of the host test executable. The parent waits with a bound
and can stop only the child it started. Keep the QoS and nonfatal watchdog tests in the test process.

Build the base tests twice. The scenario runner uses tracking and poisoning together. A second build uses
poisoning alone because its allocator bypasses the tracker. Both builds must preserve the caller's allocators
and reject an invalid release before reading the block. The test names only exist when poisoning is enabled.

Use a fresh browser profile with no shared code cache. The default configuration must execute the code
built on this Mac without compiling the engine. A different stack limit must reject that image and compile
the engine once. The compile thread uses the same decision as the page. A successful script alone cannot
distinguish these paths.

Use the registered tests in fresh ARM64 debug objects to count each filter. Source counts can include tests
excluded by the target or its build flags. Check remote ownership, profile recovery, native menus and drag
delivery. Also check media capture, frame callbacks, Opus, container parsing, Media Source and the Web Audio
graph. Use the clocked null audio output so playback tests do not depend on the runner's audio device.
Exercise the loopback transport under backpressure and after a listener restart. Closing the first window
must finish its interface endpoint before the process stops the shared workers. Cover a pending startup,
a refused submission and a window that never opened. Check the settings owner after an intermediate close.
A local page loads a script and a web font and checks underline geometry in an offscreen capture.
Another page reads a green pixel from WebGL in a dedicated JavaScript worker. Require a separate GPU process.
The blank page must stop drawing at rest. A separate child stalls during shutdown to verify the diagnostic,
exit 124 and the recovery marker. Require all scenarios, the unit tests and the Metal process tests before packaging.
LaunchServices opens the installed copy in an empty profile with a process serial number as its only argument.
Require the [initial document and browser controls](installed-window.md) in the same Metal frame.
WindowServer must show that frame before the test asks Wren to quit.

The deployment target records the minimum OS in the executable. Running the image on macOS 26 checks that
runner's SDK and runtime. It does not establish that each imported symbol exists on macOS 13.

## Forward launches to the profile owner

Use the real headless browser with a private profile. Force single-instance handling for this automation channel.
Send an address and a literal HTML path from a second process. Check their order and the active tab through the first browser.
After a final sender exits, quit without waiting for another frame. Reopen the profile with a fresh process.
The restored tabs must contain each accepted address exactly once, in order. This also checks that the owner released the profile.

## Open HTML documents with Finder

Declare `public.html` with the alternate viewer rank. The bundle must not claim the default browser role.
Trame opens two HTML files in a private debug bundle on an isolated Mac runner.
The first request starts Wren with Trame's private profile. The second must reach the same process,
window and debugging connection.
Give the files different titles and colours. Use a decomposed accent, a space, a number sign and a percent sign
in the names so a missing escape or a second round of URL encoding changes the expected address.

Only the window with an active Trame debugging endpoint registers the page panel.
Count all tabs except an optional leading `about:home` tab. Require one document after the cold open and two after the warm open.
Check the active URL, scripted title and source of offline demos in the same snapshot as the count.
After the warm open, also require the preceding tab to have the first document's exact URL and scripted title.
The panel reads only the count and adjacent tabs. The tool does not include watched values in failure logs.
Require the window's open queue to be empty and check the same snapshot conditions again after capture.
Only the profile arguments follow `--` in the cold LaunchServices request. Passing the document
there as well can open it twice.
Encode the fixture directory with Formula's percent encoder. Importing the browser URL module also
initializes its suffix table and pulls Lexbor into the tool that must build it.
The page changes its title in JavaScript. Check the centre pixel independently on each page through Metal readback.
This tests document delivery, navigation, script execution and painting without writing a browser association.
Keep the second page capture as `finder.png`. It records the content of the private debugging window.
Trame replaces the private executable with an optimised development build before it creates the disk image.
Only the installed copy supplies the WindowServer capture `window.png` and the final exit status.

## Stage local demos for the test app

The package action takes `build/darwin-resources/demos` from `wrentool build demos`.
Use the same staging step for the Windows extras. Keep the test server and its launch files in the Windows package step.
Use the checked-in site files, including font notices. Build the guests from Odin sources into a separate work directory.
The fetch page needs a guest even though it uses the optional server. Keep the worker guest from the Windows extras.

Compile objects with the pinned Odin and link them with `wasm-ld` so an Odin distribution without a bundled linker works.
Verify the index and the Wasm files before replacing the demos directory.
The staging step owns only that directory. It leaves the checkout and the other package resources available to their owners.
