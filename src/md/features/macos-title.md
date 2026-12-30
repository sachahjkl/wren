# macOS title row

AppKit owns the Close, Minimize and Zoom buttons. Trame reports their left inset in backing pixels. Wren budgets that width before sizing its tab strip or address field. `ui.title_bar` inserts the inset and sends the row center to the AppKit event pump. Wren adds no second inset, icon or trailing caption buttons to that row.

With horizontal tabs, the tab strip is the only caption. The navigation row still opens the toolbar menu on a right click in its empty space. With a sidebar, the navigation row is the caption. Its layout excludes the in-window menu button when the native menu is installed. Both layouts keep their existing controls and hit shapes to the right of the inset.

The title row uses the current window's state, including in a detached window. Offscreen windows keep Trame's caption buttons. A separate system title bar and full screen leave the AppKit controls in the system's layout. No title geometry comes from a screenshot or from the interface zoom.

The startup preferences worker captures the home path. Address submission, suggestions and navigation, including the target of `view-source:`, expand `~` from this snapshot. The lookup can lock, so none of these paths reads the environment. Convert a source view's local path before the navigation check so it sees the same file URL as the loader.

The geometry tests build the real rows on a dedicated thread because Trame marks a thread that builds frames for its lifetime. Select the fixture's UI state before reading its layout. If the worker misses its deadline, stop the test process because the worker still borrows the test state.

## Live system appearance

The AppKit event pump publishes the system color scheme in Trame's cache. Wren records the serial before its
initial appearance read so the first turn can detect a change during startup. After a successful window pass,
Wren checks the cached serial outside nested builds. A repeated serial does no work. Shutdown stops the check.
An offscreen-only run has no AppKit event pump to refresh the cache.

A new serial uses the existing appearance change path for page settings. Every browser window gets a chrome
invalidation because the check runs after the window pass. A minimized window keeps the invalidation until it
can build again. Detached views also need a frame because they can remain visible when their owner is minimized.
The next full frame still applies the existing browser look to pages that follow it.
