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

A menu activation carries its window and model revision. After polling, queue it for the shell's command phase.
A frame driven by a native callback leaves menu input for the main loop, even if it is a full frame.
A partial frame can queue an activation but cannot run its command. Before running it, verify the revision, active
tab and document, current keymap and command state. Discard actions for closed windows and replaced targets.
AppKit consumes a matched key down. Trame emits the corresponding key up only if it delivered the key down.
Do not replay native menu shortcuts through page or toolbar input.

Format each command token in bounded storage. Trame copies the model before it accepts the publication.
If Trame refuses the copy, the previous revision stays active. Reserve space in the browser's action queue
before taking an activation from Trame so an allocation failure does not consume an activation.
