# Installed window readiness

The installed launch uses the first browser window and the normal startup route. With an empty home, AppKit's
process serial argument leaves no address, so Wren opens the embedded `about:home` document. The art option is
off by default. `about:wren` is an explicit offline alternative. Neither page needs the demos directory or a server.
Read Trame's request on the profile worker. Keep the environment lookup off the main thread.

Trame checks the readiness flag inside Metal submission. Wren leaves it off until a full frame has submitted the
current document and chrome. The next full frame can offer proof only if its chrome and page draw still agree on
the current document. Scope the flag to that submission so a later chrome-only frame, another tab, or a detached
view cannot inherit it. Trame checks command completion and matches the submitted pixels against WindowServer.

Reuse the navigation phase and the page draw's successful path. Layout preparation alone does not establish a draw.
A pending load, error page, held page or empty document does not establish initial content. The readiness check
belongs to the startup window; it does not follow the renderer when another window uses it. It is independent of
Finder delivery and the development endpoint. No startup or frame code waits for the capture.

The browser owns the document checks and the decision to request a second frame. The Darwin adapter
owns the native surface check and the readiness flag around one Metal submission. The document checks
also run in offscreen tests on other systems.

The pixel verifier uses the default horizontal chrome in the installed copy. Check text inside the
address field, below the tab strip and away from the toolbar buttons. Match the chrome and the page at the same scale.
The installed home and the Linux and Windows package captures share the page check. Check the search button,
input background, orange release icon with its white bird, and all four strokes of the bold W together.
The separate Finder development test uses the blue icon. Ordinary captures do not require the release home.
The ordinary home template contains exactly two images. A successful header probe can still leave
both placeholders on screen while the decoder works. Require texture draws for two distinct image
nodes of that document during the same full paint. Replaced items draw immediately even when the
compositor reuses other pictures. Ignore repeated draws and child documents. Keep the art view and
local documents independent of these images. The installed capture checks the larger icon against
the search row at the same scale. The small footer icon needs a draw but has no pixel probe.
For the scripted local page, check the colour inside each viewport quadrant in order.
If the pixel check fails, report the PNG dimensions and page result at each candidate scale.
Also report the longest ordered caption match on one row and the number of address text bands.
Each band requires enough adjacent-pixel contrast on consecutive rows. The check does not read the address.
Keep the synthetic document capture in `build/macos/document.png` on the isolated macOS runner.
The installation directory is temporary, so a failed pixel check must leave the capture outside it.
The [package checks](macos-checks.md#open-a-scripted-page-in-the-installed-copy) keep these launches separate from Finder delivery.

## Wait for Metal without delaying input

Each browser window and detached view keeps its own pending picture. AppKit treats a native paint request
as input, so leaving that flag set during acquisition prevents sleep. Keep the pending picture in Wren instead.
Check the resized surface without requesting a drawable when choosing the next wake. A free surface needs
another pass. A busy or invisible one waits for an event. A retry can only shorten an existing deadline.
On Mac, reserve one pacing slot for the full picture across builds. Acquire while the clock advances.
If the drawable arrives early, include the slot in the event wait instead of sleeping in that window's pacer.

AppKit can report a covered window as visible. Suspend ordinary drawing until exposure requests a repaint.
Keep the surface and its drawable available for an explicit capture. A covered window cannot prove installation.
Keep the remote command timer active during capture preparation even when animation no longer drives the loop.

Deliver input, menu commands and worker replies even while drawing is deferred. Rebuild the latest state on
resumption. Only request a drawable at the drawing boundary. A script can use a ready drawable for chrome;
the enclosing full frame must check again. A chrome picture cannot discharge a pending full picture.
Keep quiet maintenance quiet on retry, and keep captures and counted frames due until submission.
Neither acquisition nor a skipped draw counts towards the two full submissions for installed window proof.

## Observe installed document opens

The document check creates an empty request file in the private runtime directory that Trame passes to Wren.
The profile worker accepts the request only for a Trame launch with readiness enabled.
The installed home check does not create a request.

Count ordinary arguments and protected paths given to address preparation. Count only nonempty prepared addresses.
Record the active window's tab count before the first explicit startup open, after any restore.
If startup only restores the session, record the tab count at the end of startup navigation.
Count a Finder notification and its paths when Wren takes its batch from Trame.
Moving a claimed batch to another window does not count it again.
Keep FIFO delivery and open identical paths in separate requests as separate tabs.

Record the active window's tab count, the Finder open count and whether a Finder batch is pending at the first
successful submission that offers readiness to Trame. Trame can retry the native capture, so the submission
gives a count at one point in startup. It does not identify the captured image.
Keep the counters on the browser loop after startup preparation. At normal shutdown, the shutdown worker
atomically replaces the request with a private, fixed-size report through the profile writer. Use the same
AppKit shutdown deadline as the other steps so native completions can run during the write.
Each count saturates at 255. Wrentool reads the report after the process exits and prints only counts and
flags, before checking the captured pixels. A missing or invalid report fails the document check.

The installed document fixture passes one protected path on the command line in a fresh profile.
Require one startup open and one tab at readiness. Require zero Finder batches, paths and opens through
shutdown, even if the pixels match. The readiness snapshot alone cannot detect an extra request after
the first submission. This expectation belongs to the test driver because the fixture sends no Finder
request. Real Finder requests still use FIFO delivery, including repeated paths during startup.

Run the installed report expectation in the Linux unit tests and the Apple plan without a window.
Run the report format test in the normal and poisoned Linux suites and in the Apple plan.
The Apple plan also checks the browser counters. The Finder FIFO test checks each claimed notification
and repeated path.
