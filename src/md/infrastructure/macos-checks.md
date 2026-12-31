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

The WebGL child does not present HTML video. Require a separate page capture for VP9, AV1 and H.264
before packaging. Check two presentation times in each capture sequence, including the surrounding page.
Use the four MP4 fixtures to check the native decoder separately. Verify 8-bit and 10-bit planes, reordered
timestamps and the last frames after the input ends. A single missing frame fails the decoder check.

Run the movie selection with Cisco OpenH264 installed in a fresh private home. CI requests
`wrentool test darwin -CiscoOpenH264` explicitly. The launcher uses the same installer as
`wrentool fetch openh264` and checks the published file before running a test. An installation or
verification failure fails the command before any codec-dependent selection runs.

Mark selections that require the installed codec with `requires_openh264 = true` in
`src/tools/wrentool/darwintests/plan.fm`. Give each filter its exact registered count.
These selections share the verified home for one run and use the production decoder and path.
Each selection must leave the installation intact for the next one.
Keep an explicit decoder selection separate from automatic playback. A runner that can use hardware for
the High profile must still decode the reference files with Cisco's library. Check that the published
availability changes after a missing or altered file in another private home. Keep the verified home intact.
Selections keep separate working directories and the same empty-environment and loopback-only policy as
the other selections. The launcher removes the home after the run. The job never caches, packages
or uploads the codec. The disk image has no test mode.

Without the flag, the launcher skips the selections that require OpenH264 and never downloads it.
Keep separate selections for Main AVC, HEVC, presentation order, support and installation with no
codec in their homes. Run the synthetic OpenH264 and AVC tests, Settings > Media tests and the
license test without the codec. Compile the reference license into the test so it can check the complete
HTML in an empty working directory. The test needs neither a checkout nor a copy of the codec.
The manual archive tests under `WREN_TEST_CISCO_OPENH264` still require both original files.
The Apple job uses the production installer, which leaves no archive.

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
Use that same native engine image for the browser and headless tests. The evaluation tests hold the document
between headers and body. Compiling a cold engine in that interval can consume the whole request deadline.
Send an evaluation through the local Unix socket while the tab waits for its first script.
Change the selected tab before releasing the document. The original tab must supply the saved value.

Restore a local session whose first document comes only from its saved service worker.
Check the first navigation and a clean restart with both the embedded code and the development override.
Keep the shared code cache off. A previous run must not supply the machine code.
Run the IndexedDB pages and the final allocation check in the same process. A process per test hides retained storage.
Require every JavaScript assertion and both runner summaries before packaging.

Use the registered tests in fresh ARM64 debug objects to count each filter. Source counts can include tests
excluded by the target or its build flags. Check remote ownership, profile recovery, native menus and drag
delivery. Run the page tests with allocation tracking and poisoning. Include coalesced pointer events:
their Wasm callbacks create DOM attributes that the test must release on the same heap.
Also check media capture, frame callbacks, Opus, container parsing, Media Source and the Web Audio
graph. Use the clocked null audio output so playback tests do not depend on the runner's audio device.
Keep the four offscreen tab drag cases separate from the AppKit focus and stacking check.
Run the three pending picture tests without a desktop. Check that the earliest retry wins and a slow
acquisition leaves another window's pacing slot available. Use a simulated clock for the delay measured
on Tower. A deferred picture must retain both counted frames and invalidations until submission.
The installed window test uses opaque identities for its window and layer. Keep its surface probes passive:
no AppKit message or drawable request can use these identities.
Only `test darwin -Ui` can open native test windows. The packaging job opts in on its private desktop.
Verify menu order in both the browser and the detached console. Include physical modifiers, clipboard replies
and document changes during site data operations. A stale test count must block the disk image.
Exercise the saved selection across page callbacks, worker refusals and shutdown. Test clear and restore
while a second view holds the old cookie, cache or storage inventory. Decoder completion can follow a clear.
Exercise the loopback transport under backpressure and after a listener restart. Closing the first window
must finish its interface endpoint before the process stops the shared workers. Cover a pending startup,
a refused submission and a window that never opened. Check the settings owner after an intermediate close.
A local page loads a script and a web font and checks underline geometry in an offscreen capture.
Another page reads a green pixel from WebGL in a dedicated JavaScript worker. Require a separate GPU process.
Repeat the check over the remote JSON connection to a fresh browser. After the worker closes, match the GPU
process identifier and start counter to its normal exit. A missing status or an older child's exit fails the check.
The blank page must stop drawing at rest. A separate child stalls during shutdown to verify the diagnostic,
exit 124 and the recovery marker. Require all scenarios, the unit tests and the Metal process tests before packaging.
LaunchServices opens the installed copy in an empty profile with a process serial number as its only argument.
Require the [initial document and browser controls](installed-window.md) in the same Metal frame.
WindowServer must show that frame before the test asks Wren to quit.
Use Trame's Metal renderer for the browser controls and page. The window check reads the submitted texture
after the GPU finishes. A driver can omit presentation timestamps. In that case the visible pixels still
have to match the submitted frame.
Verify the saved WindowServer pixels with wrentool before uploading the image.
Require the start page's search button, field and wordmark in the page region.
Require all three active AppKit caption buttons in order and a separate address text band above the page.
Match one complete sRGB palette per candidate scale. Use the measured macOS 26 interiors and retain the
previous palette for older appearances down to the macOS 13 deployment target. Select by pixels instead
of OS version because the verifier can read captures from another host.
Keep the five interior samples per button and the maximum difference of 36 on each channel for each sample.
A wider tolerance or a match assembled from different palettes can hide a wrong button colour.
Require the page, buttons and address band at the same scale. Check both 1× and 2×.
The verifier does not read browser state or accept the Finder debug screenshot as evidence.
If the verifier rejects the capture, discard the disk image.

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
Trame replaces the private executable with the release build before it creates the disk image.
Both builds use the same native archive and JavaScript image. Only the private build accepts the debugging connection.
Only the installed copy supplies the WindowServer capture `window.png` and the final exit status.

## Open a scripted page in the installed copy

The [Darwin workflow](../../../.github/workflows/darwin.yml) sets `installed-document: build/wrentool`
with `window-test: "true"` on Trame's package action. The action first opens the signed copy from the disk
image with only the process serial argument. Wren shows `about:home`, saves `window.png` and exits normally.
Then the action runs `build/wrentool installed-document <absolute-app-bundle> <absolute-install-root>`.
The first path identifies the signed copy under `Applications/` in the private installation root.
The second path identifies that root, the parent of `Applications/`. Trame resolves both paths before invoking wrentool.
A nonzero exit fails packaging before the action removes the copy or the workflow uploads the disk image.

The second test starts a new process with a fresh private home and profile. LaunchServices passes the local
HTML path as a startup argument. The separate Finder test sends open-document events to the private debug bundle.

The fixture starts with a plain background. Inline JavaScript gives four viewport regions distinct colours.
A visible caption follows the blocking script in document order. The backgrounds alone do not count as contentful
paint. The caption satisfies that gate and stays clear of the pixel probes. Require the four colours in their
respective parts of the visible window and check the same browser controls.
Keep the fixture outside the application bundle. Use neither a server nor an interface endpoint.

Check the home capture even if a later document check fails. Keep the synthetic Finder, home and document
captures together on success. If installation fails on master, keep only the available captures for one day
to locate a pixel mismatch. The image still needs both installed launches and both pixel checks.

## Stage local demos for the test app

The package action takes `build/darwin-resources/demos` from `wrentool build demos`.
Use the same staging step for the Windows extras. Keep the test server and its launch files in the Windows package step.
Use the checked-in site files, including font notices. Build the guests from Odin sources into a separate work directory.
The fetch page needs a guest even though it uses the optional server. Keep the worker guest from the Windows extras.

Compile objects with the pinned Odin and link them with `wasm-ld` so an Odin distribution without a bundled linker works.
Verify the index and the Wasm files before replacing the demos directory.
The staging step owns only that directory. It leaves the checkout and the other package resources available to their owners.

## Check the OpenH264 control in Settings

Build the real Media settings page in an offscreen browser window. Inject a press and release
at the control's layout position. The test substitutes only the worker's codec operation.
Opening the page must request a check. Only the click can request an installation.
Keep the fake response blocked until the browser closes the originating window.
The surviving window must show the pending task, then its result, without submitting again.
Keep the provider notice visible throughout. This check needs neither a codec nor network access.
The separate installer check covers the real HTTPS download.
