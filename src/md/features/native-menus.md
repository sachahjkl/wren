# Native browser menus on macOS

Use Trame's per-window menu model for native browser windows. Keep the toolbar, tab controls and context menus
in the browser. Hide the main-menu button only when the window has accepted a native model. Offscreen windows
and other systems keep their current controls.

AppKit owns About, Hide, Quit, Close Window, editing and the standard window controls. Wren publishes browser
commands whose actions are available on macOS. Their labels, states and key bindings come from the command
registry. Offer a key equivalent only if Trame can represent the first effective binding. Other bindings follow
the normal shortcut path. Command-W belongs to Close Window. Close Tab remains a separate browser action.
The palette keeps its own shortcut handling so its recorder can capture those keys.

The native menu uses a fixed list of command IDs. Resolve them once per window. Outside the build, sample only
their bounded state predicates. Refresh titles and key equivalents when the language or keymap changes.
Publish only when the model or its target changes. Do not copy page titles, addresses or profile records.

Publish after both full frames and chrome-only builds. A chrome-only build can change the active tab or open the
palette while page work continues. Read only the tab's identity, document tag and bounded browser command state.
Keep the frame gate closed to nested frames during publication. Trame installs the model before processing
the next native input batch. A frame driven by a native callback leaves publication to its enclosing frame
or the main loop.

A menu activation carries its window and model revision. Its Trame index is the number of events that precede it
in the current poll. Run commands at the current index before routing input. When events precede a command,
route them and build the interface once. Run the command at the start of the next main-loop frame. Read the
next index after each command, even at the end of the event slice. This keeps edits on their original tab
without a second UI build or a separate edit handler.

If events remain after a command, use the next main-loop frame for those events. Until the batch ends, keep
Trame's borrowed event data and menu revision. Do not poll that window again. Chrome-only and native callback
frames leave native input for the main loop. A failed token copy leaves the command and its following events
in place; a rejected command consumes its token and leaves the remaining input in order.

Pending native commands count as input even when a secondary window has no ordinary events.
A minimized window rejects the rest of its current batch and newly queued commands without a frame.
Discard commands through Trame without copying their tokens. Keep ordinary input when a command alone is rejected.
Before retiring an unread slice for a minimized window, deliver its live clipboard completions.
Once the pump accepts a close request, reject the remaining commands even if the close is later refused.
If the browser refuses a close and the window stays live, keep its unread input.
The browser and detached console use the same event cursor. Each window decides when its commands can run.
In desktop tests, inject tokens relative to the next poll. Queue a separate event for the following poll
to detect a second read while the console still borrows its first batch.

Before running a command, verify the window, revision, active tab and document, current keymap and command
state. Discard actions for replaced targets and windows that close or queue a close request. Save, View Source
and QR Code use the same availability checks as the browser menu. Publishing their state does not inspect
the page contents.

The QR request belongs to the window that received the command. It keeps a copy of the selected address.
Changing the tab or the front window before the build does not move the request. Close the request with its window.
Open the view with the window's instance. An explicit pending open takes precedence over an answer from the previous
opening. Opening again does not depend on the address of the string allocation.

AppKit consumes a matched key down. Trame emits the corresponding key up only if it delivered the key down.
Do not replay native menu shortcuts through page or toolbar input.

Format each command token in bounded storage. Trame copies the model before it accepts the publication.
If Trame refuses the copy, the previous revision stays active.
