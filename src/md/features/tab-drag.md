# Moving a tab between windows

Move the existing tab. Reopening its URL loses the live page and its history.
Use screen coordinates when available. On Wayland, let the compositor carry
the window when it can. Otherwise render the title once with the loaded UI
font and the current chrome palette. Bound the text before measuring it.
Use one sidebar row or horizontal tab in client pixels. Scale the size limits,
padding and rounded edge with the source DPI. Record the press as a fraction
of the tab box before reordering moves it. Map both axes to the opaque card
inside its shadow. Once an accepting strip draws the tab title and icon in
the gap, hide the floating card. Restore it on leave or rejection. A source
placeholder alone never hides the card. Drawing only the title excludes page pixels
and the close button without waiting for a GPU readback.

Fade the tab while it moves. When a new window takes ownership before release,
keep a visual placeholder in the source and fade the live tab in the new window.
The placeholder owns no page. Remove it and repaint both windows when the drag
ends. A cancelled carry returns the tab to its source slot.

The system drag blocks the normal frame loop. Each browser window must answer
in its own coordinates during the drag. A queued answer arrives too late to
show the gap or reject a drop over the page. Paint the target as the gap moves
and once more when it disappears. Restore each window's drop handler afterwards.
An accepted local move is final even if the compositor reports cancellation.
Nested frames can change the window list. Keep only the IDs of the carried
window, source and current and previous targets across paints. Resolve each
ID just before painting it.
