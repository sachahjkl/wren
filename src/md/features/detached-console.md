# Detached console

The browser window owns the detached view. Trame follows the owner's title mode in its view step.
Poll the detached window after this step so the platform applies the change, including when the owner did not build.
Use Trame's pending work predicate and its event batch. Trame owns clipboard replies until the next poll of that window.
The view's text fields write to and request replies from the detached window. A hidden owner does not have to build.
Queue explicit text copies on the detached window. On Linux and macOS, that window's poll dispatches the copy.
The owner's loop can wake for a worker's post to the view. Polling the owner must not publish the console's copy.

Only the outer pass polls the detached window or steps its lifecycle. A native paint callback leaves the input batch
alone. The outer pass delivers input even when the surface cannot present. A close already reported by Trame cancels
the batch and reattaches the view once. Keep the next owner step due even when the owner is minimized.

On macOS, the detached developer tools show Settings and New window when the console is selected.
AppKit keeps its standard editing and window commands. Build the two items from the command registry.
Resolve both commands before sampling the menu target. The first lookup registers their IDs and can
change the keymap revision. The revision and key equivalents must describe the same keymap.
Trame gives each activation the index of the next event in the batch. Build the prefix before running the activation.
Run the activation before delivering the suffix. Read the next index after each take, even at the end of the batch.
Equal indices keep queue order. Use at most one activation and one build per pass to leave room for other windows.
Keep the borrowed batch due without polling again until its last event and activation have been consumed.
Build intermediate input without presenting it. Present the final build once the batch ends, if the surface can draw.

Run commands outside a UI build and under the frame gate. Check the publication, view, owner, tab and document before
running each command. A changed target invalidates the remaining activations in that publication. Publish again
after the batch ends. If a command closes the target window, drop the batch without reading the next index.
Leave window creation and navigation to the browser commands.

Enter the gate's Building stage once, after polling and close admission. The stage also covers menu dispatch,
so a native callback cannot start a frame while a command changes the target. Build the ordered input in the
same stage if the view and owner are still live. The build remains due for input even without a drawable surface.
