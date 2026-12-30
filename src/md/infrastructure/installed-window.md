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
address field, below the tab strip and away from the toolbar buttons. Check the home search button,
input background and wordmark together. For the scripted local page, check the colour inside each
viewport quadrant in order. A page witness and the chrome must match in the same capture at 1x or 2x.
The [package checks](macos-checks.md#open-a-scripted-page-in-the-installed-copy) keep these launches separate from Finder delivery.
