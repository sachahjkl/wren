# External file drops

The pointer announces a file offer before it gives the page access. Keep only the offered file count in the
protected data store. An offer that gives only its MIME types can announce Files without a count. Never inspect a
path during enter, motion or leave. The protected store exposes string types and the file kind, but no file
metadata, paths, objects or handles.

Use the offer identifier from each native event, including events for a tab drag. A poll can contain a drop
and a later enter for the same window. Match the payload and the effect to their offer. A zero identifier
cannot identify a payload. Take the terminal batch before the next poll and retain its original allocator.

On release, resolve the target and dispatch the final dragover. A blocking worker classifies the paths that
arrived with this release, once and in source order. The worker holds no page or DOM state.
It distinguishes directories from files with the same stat used for file
metadata. Missing paths do not become page objects. The browser's open-files action keeps the original path order.
The worker can release a detached batch after the original window has closed. A leave can transfer a batch
only for disposal.

Scripts can keep a DataTransfer beyond the session and the lifetime of the worker pool. Pack the immutable
file metadata on the worker. The last reference can then free the storage in constant time on any thread,
without scheduling more work during shutdown.

Use a single buffer for the browser's file URLs. Store a byte offset for each boundary so a frame can open
one URL directly. Cancelling the remaining navigations releases the entire buffer without walking the list.

The loop accepts the result after it sees queued cancellation events. Only the original window, tab, document and
drag session can consume it. A new enter, matching leave, Escape, closed target or replaced document invalidates delivery.
Detach the drop target before removing the window from the browser's window list. A browser-open job has no page
watch, so window teardown must cancel it even if the worker has already posted its result.
Keep the original data store identifier across every listener. If a listener starts another drag, detach the
old watch without clearing the new drag's caret or ending its session.
Use the store identifier to recognise the session after dispatch. The allocator can reuse the session address.
If dragleave ends or replaces the session, do not send a follow-up dragend.
The loop publishes the prepared file list as one unit and fires drop at the release target without replaying motion.
Access is available only in the read-only drop event. The regular Entries and File System Access paths apply to
the delivered items. If the browser opens the files, it starts one navigation per frame so a large batch does not
monopolize a frame.

Dispatch the HTML drop once, with the full file list. If the event permits a file input default, take the input's
accept, multiple and file limit after the listener returns. The listener can change these values, change the current
selection, replace the drag session, or cancel the default. Keep the data store protected again before sending work
to the pool. The worker receives only the released files, the filter and an immutable selection reference.
If all offered paths are missing, an accepting file input still receives drop with an empty file list. It keeps its
selection and consumes the drop so the browser does not open the missing paths.

Apply the filter in source order. Skip folders and stop at the input's file limit. Compare the resulting paths
and names in order with the previous selection. If the selection changed while the pool worked, compare again
against the latest selection without filtering the release again. Store each selection in packed, immutable
storage so taking a reference, replacing a selection and releasing either takes no work per file on the loop.

Before applying the result, check the window, tab, document, drag session and connected, enabled file input again.
A newer drag or cancellation ends the pending default. An empty result has no effect. Equal selections fire
cancel; different selections fire input and change. Synthetic data transfers and picker results remain synchronous.

## Offscreen file-drop tests

An offscreen window needs Trame's local drop target even in an elevated
process. Trame registers no native drop target for that window.
Keep the elevation guard for native windows, where Windows uses its elevated file-drop path.
On Linux, a private user namespace can run the end-to-end scenario with effective UID zero.

Enable the offscreen target through the browser's drop setup before injecting events. Trame refuses injection
into a disabled offscreen target. Match enter and release by their offer in the same poll.
To test a target that goes inactive, queue the release first. Then disable the target or mark its browser window
as closing before dispatch. The browser must consume that release without starting a file job.
Create and remove fixture files on a worker between frames.

## Finder document opens

AppKit sends ordered batches of absolute file-system paths to registered browser windows. Register a window
after its browser State is ready. Remove it from routing at close and register it again if close is deferred.
Detached views cannot receive Finder opens. Keep one batch in flight across the browser.
Leave later batches in Trame's FIFO. After a full poll, convert at most one path to a file URL and open a new tab.
Encode the original path bytes once. Do not inspect the file or send a page drop event.

Select the first new tab in each batch. Later tabs open in the background so intervening tab selections stay in effect.
Keep an open pending through nested chrome-only frames. Restore a minimized target after its poll and deliver on a full frame.
Count pending opens as loop work before waiting. Move any remaining paths to a surviving browser window
on intermediate close. Leave them ahead of later batches, even when Trame has assigned the next batch
to a different window. Release the owned batch when it ends or the browser exits.

## Drags from the page

The pointer gesture keeps the data store from dragstart through release, cancellation and native hand-off.
After a DOM listener returns, only that gesture and store can receive more events or caret updates.
Retire a stale gesture without ending the replacement session or clearing its caret or drag image.
