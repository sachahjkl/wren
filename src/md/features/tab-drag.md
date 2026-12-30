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

For queued events, the last drag's time span only limits the search.
Read the tab payload from the event's own offer. Other offers still go to
the normal drop handler. Take each terminal tab batch once. A leave or
a release without Move consumes the batch without moving the tab.

On macOS, each enabled native drop target advertises copy alone for file
drops. Apply the same rule when a tab drag temporarily enables a target.
The native destination accepts file URLs. The browser moves tabs separately
and does not classify a file drop as a tab move by its timestamp.

On macOS, keep the source window key while it owns the press. Order a
newly detached window without activation after moving the tab into it.
Activate the receiver on release, including a detached window that keeps
the tab. Losing the press returns a detached tab to a source that can
still receive it. A closing window cannot receive the tab or take focus.
Keep the source's developer tools in place until release. Reopening their
separate window during the carry can take the press from the source.
If the source closes first, hand its developer tools to the surviving
carried window after close admission and before destroying the source.
A refused close leaves ownership intact. If the carried window closes,
end the drag and let the normal close discard its tab.

Use the AppKit desktop in top-down points for the carry. Use the screen point
that Trame records with each move and release. A later pointer move,
window move or scale change must not change that point. An injected event
without a screen point gives source backing pixels, even outside the source
bounds. Convert them with the current source geometry. Convert the
screen point to target backing pixels with the target scale before reading
the drop zone or calculating the slot. Keep the grab offset in points as
the carried window crosses displays. While a target shows a gap, park the
carried window out of the way. Restore its previous position if it stays
parked when the drag ends or a close is refused. Even a successful drop
can leave an empty window whose close is refused.

Walk AppKit's visible window order from front to back. Skip the carried
window. The first native frame that covers the pointer decides the drop.
A console window or a browser window with no tab strip at the pointer
blocks the windows behind it. Offscreen tests have no native window and
use their existing virtual pixel coordinates and window list.

Check the target and the copy offer before dispatching a file drop. A page
keeps its existing option to take the drop. Otherwise, use the existing
user navigation path if the file-drop preference permits it. Do not resolve
paths to choose the effect over the browser chrome.

The shared page drag session still reads file metadata when it builds the
protected payload. Moving those reads to a worker needs a page API that accepts
a prepared payload without exposing file contents before the drop.

Trame retains terminal payloads by offer until the application consumes
them or polls again. Dispatch events in poll order. Finder's Open Documents
event uses a separate path.
