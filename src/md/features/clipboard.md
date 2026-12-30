# Browser clipboard requests

Give page edits, web requests, Trame editors and confirmed Vault writes one order across browser and detached windows.
Reserve a ticket at the gesture, before capture, worker preparation or native submission.
Trame reserves during its build. Its callbacks change only the order; the owner loop advances page requests.
A page read can share a prefix with other submitted page reads. A field takes its turn at the head.
A write waits for older reads so polling another window first cannot change the text they see.
Use Trame's asynchronous reads on Linux and macOS. Read on a worker on Windows.
The selection reserves its position before dispatching copy. A listener's read sees the preceding write
in request order, including a write that the listener requested before the read.
If the listener cancels the default copy, skip its position without releasing the capture's storage early.
Keep the original deadline and target while a read waits. Recheck both before submission and delivery.
A rejected or expired read does not hold the queue. An expired submitted write still holds its position
until its original window acknowledges it or closes. It can still publish after its caller's deadline.
Keep the taken reply owned by the input batch through delivery, even if a nested poll runs.
Prepare confirmed writes on a worker and submit them on the window thread on all three platforms.
Cut prepares plain text. A selection prepares text and HTML together, with the source URL for HTML.
Pass the text presence separately from its length. An image-only copy does not offer text.
Give the worker retained immutable pixels. Pack padded rows on the worker and let Trame encode PNG once.
Submit only to the native window that reserved the turn. Admission transfers ownership but does not release the turn.
The browser does not copy rich bytes, wait for the clipboard or treat a poll as confirmation.
Capture a DOM selection on its owning thread. Keep boundary paths, traversal cursors and copied pieces in the
request's arena. Bound each turn by both traversal steps and copied or inspected bytes. Resume at the saved
offset even within one text node, tag or attribute. Skip subtrees before the selection.
The worker supplies fixed memory blocks from the request arena. The page thread uses only the supplied memory.
Check the document tag and the selection, DOM and style revisions on each turn. If anything changes, discard
the request. Resolve the original page again before each turn; the capture keeps no page, DOM or style pointer.
If the write needs its source URL, capture it in slices and also check the document's URL revision.
Record rendered-text decisions and markup pieces. Reuse the synchronous serializers' text and markup rules.
Once the capture is ready, a worker can assemble both formats after the document is gone.
If capture or serialization cannot allocate, do not publish either format. Destroy the request arena off the page thread.
Copy borrowed form and guest text before either owner can change it.
Reserve the publication order and deadline at the original Copy command. Capture the document identity and
selection revisions then, before any worker can run. Start with an empty arena. The first worker supplies memory.
Resolve the start of a backward selection with the same bounded traversal that orders both endpoints.
Dispatch the cancelable copy event there before traversing the contents. A listener can navigate or change the selection.
Resolve the page again after it returns. Recheck the revisions and the original tab before submitting the prepared write.
The loop never lends a page pointer to a worker. Cancellation retains the slot until the outstanding callback returns.
After a copy listener runs, recheck the owner, deadline and capture before reserving another block or starting serialization.
An expired or refused capture retires in its original slot. A newer write can proceed before the worker frees that slot.
On shutdown, drain posted and local continuations before freeing any remaining snapshots.
Successful submission transfers ownership. If submission returns zero, the browser still owns the preparation.
Only a successful write reply with the submitted ID and matching event owner confirms publication.
Keep one submitted write at a time across windows, in request order. Workers can prepare writes out of order.
Trame owns its editor reply. Observe its write acknowledgement without consuming it from the input batch.
If Trame cancels after admission, retain the native write's turn until acknowledgement or native destruction.
Cancel editors at logical closure and retain their write acknowledgements until that turn can retire.
Tick editor deadlines even without a build. Wake the next owner when the head changes.
If a minimized browser polls a toolkit paste reply, move its data out of the native batch.
Return the reply to its State in the next build if its ticket still holds the turn.
The Copy Address command, the QR dialog and the site panel reserve a write at the gesture.
Copy the address into owned storage within the borrowed-text limit. Refuse an oversized address in full.
Prepare the write on the worker. Use the same tickets as page edits, fields and Vault writes across windows.
The snapshot belongs to the requesting window, independent of the selected tab or the open dialog.
Require the original live window and ticket before submitting or announcing the write.
Announce success only after delivering the matching successful reply to that window.
Keep other ordinary text copies on their existing path without acknowledgements.

The browser reserves a bounded slot before requesting native work. Only the original window's event stream acknowledges it.
Take the browser's reply from the current input batch before any nested poll can retire its data.
Keep the native menu's event boundaries. Deliver the reply after routing page input.
Use document and field identity for delivery. Drop a form reply if the tab, document, focus, or edit state changed.
A web promise belongs to its original document, even if another tab is now visible.
The JavaScript test uses the process allocator for its page, loop and cleanup. Wasm callbacks create
promises and queue page tasks on that heap. The loop completes those tasks after the callback returns.
Reject a surviving document's promise if its reply arrives in its former window. Closing the original window or missing
the reply deadline also rejects the promise.
An admitted write retains its place in the publication order until its window acknowledges it or closes.
Check clipboard permission before submission. An offscreen browser confirms publication to Trame's private clipboard
through the same event path.
An extension's offscreen document has a tab ID but does not belong to a window's tab strip.
Bind the request to the active browser window when the browser reserves its ticket.
At native submission and reply delivery, require the same live document in the extension's offscreen registry.
Keep the original window checks and the read's navigation checks. Do not select a new window when focus changes.
A page without a browser uses the page package's in-memory clipboard.

Dispatch the cancelable paste event after a successful read. Dispatch the cancelable cut event before requesting the write.
Check the edit again after each cancelable event and when the reply arrives. Delete the selection only after publication.
A minimized window drains replies in order, but cannot apply a cut.
Returning to a window or cancelling a navigation does not restore a pending cut's authority.
Dispose of a taken reply and any unsubmitted preparation on a worker.
Each worker completion and input batch keeps its original browser as its owner.
If the pool refuses disposal, retain its slot and retry. Drain accepted work and dispose of retained data during shutdown.

## Temporary text on macOS

The Vault lends copy text for one call. Take a bounded snapshot and wipe it on the worker before freeing it.
Wipe prepared text there too if the browser did not transfer ownership to Trame.
Use the browser's write order across windows. A newer Vault request makes older unsubmitted Vault writes stale.
An admitted write retains its place. A refusal leaves any confirmed publication's protection in place.

Start the delay when the browser collects a matching successful write reply, even if it later abandons the input batch.
Announce the latest requested copy only when the browser delivers its confirmation.
Keep the announcement in the window that requested the copy.
Keep the opaque change count, not the contents. A successful Vault copy without a delay or change count replaces the prior timer.
Use the same write order to submit the conditional clear. If the origin closes, use another browser window on the same clipboard.
If the clear loses its window before the reply, retry the same condition on a surviving window.
If no window can use that clipboard, stop the clear. Bound retries when the native queue refuses admission.
A matching clear reply settles the attempt. A negative reply does not authorize an unconditional clear.
Stop pending work and cancel the timer at browser shutdown.
Trame checks the change count without reading the data. AppKit does not offer an atomic compare-and-clear operation.
