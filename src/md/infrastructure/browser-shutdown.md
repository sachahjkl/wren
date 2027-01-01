# Browser shutdown

Close single-instance admission when the last loop turn ends. Wait for in-flight handlers on a worker.
Apply accepted launches on the browser thread before it captures the session. Keep the profile claim through
the final save, detached toolkit writes, and private-profile cleanup.
Use the live window's toolkit wake on Darwin too. Before an intermediate close, publish the next
wake target and let an in-flight listener wake finish before retiring its window.

Close all toolkit post queues after their last build. Stop the producers before a worker drops the queued replies.
Keep each State alive until this worker returns. Begin installation teardown on the interface thread before
closing the views or destroying the renderer. Finish installation at the same address on a worker.
Take its pending launch only after finish. Send the launch request from a shutdown worker after releasing the profile.
A refusal reports how to reopen Wren.
Keep launch paths and arguments out of the error. Finish cleanup before returning the failure to the caller.
Acceptance by LaunchServices does not establish that the new copy started.
Check the full shutdown deadline on the launch worker after preparing the arguments. Scheduling a worker does not renew
the budget. If the deadline expires before launch, leave the installed copy ready for the next manual start.

A wake can cover several replies. The shutdown fixture waits for the task pool to settle and checks
publication in each queue without draining it. This keeps replies pending even when an earlier post
already woke the window.

On intermediate close, rebind Setup before closing the old State's post queue. A refused rebind leaves
the old State and its post queue live. Setup's jobs and retired watches can still borrow Wren's choices
and file types after the modal closes. Keep those values through the worker's finish.
The updater borrows only a stable installation identity. It records the installed version under the
placement lock even if no further frame runs. Its lifetime is independent of the active window.

Remove a closing browser window or detached view from the live lists before releasing its State.
Close admission, detach picker and palette writes, and let discarded replies release their borrows.
The interface thread checks readiness between frames. Cap idle waits while a retirement remains,
since a font job can return its last borrow without a wake. A surviving window keeps the shared renderer.
Keep the retired State, its window and its surface until the borrows end. Release detached views before
their owner. At final shutdown, discard all remaining replies before waiting on a worker under the
existing budget. Finish States and release native windows on the browser thread.
Wren owns native windows directly. After admission, stop frame callbacks and close the post queues of all live
browser windows and detached views. Then withdraw them with Trame before waiting for shutdown work.
On an intermediate close, withdraw only after the successor accepts the existing dependencies.
Wayland releases the window role at withdrawal and keeps its native surface until the renderer releases it.
AppKit's close delegate only reports the request. Withdrawal dismisses native panels even without that request.
Temporary hiding keeps its existing path.

Prepare the interface endpoint and start the toolkit chores on a startup worker. Only the initial window
can submit the start. It owns every submitted server, including one that is pending or refused.
Register the panel and demo states on that window's first ready frame before servicing requests.
The window record stays at the same address when the window list changes.

Detach the interface endpoint from the live State on close, even if startup is incomplete.
On intermediate close, publish the detached server to a dedicated worker through its reserved submission slot.
If publication fails, retain the server for the shutdown worker. Final shutdown drains and joins the
dedicated worker before stopping the chores. Taking the server does not mean its transport has stopped.
The chores can still own the startup job while transport cleanup runs. A replacement window never inherits the endpoint.
The shutdown test holds a running finish at an outstanding encoder. The chores must still accept work when
shutdown starts draining the finish worker.

The browser thread owns the windows, renderer, loop callbacks, pages and script runtime throughout teardown.
After the final turn, Trame keeps the native pump available on the process main thread without building another
browser frame. An offscreen harness on another thread uses a worker without a native pump. Worker jobs keep the
caller's Wren context and have their own temporary allocator. Refusal cannot authorize freeing borrowed state.

An autonomous Wren ending on the process main thread offers Trame the absolute deadline from entry to shutdown.
Arm it before hiding a window. Keep it through native destruction, profile release, relaunch and log closure.
Worker calls inherit the deadline. They can ask Trame for a shorter bound without moving the process deadline.
Only a successful admission transfers deadline enforcement. Wren keeps its diagnostic reporter in that case.
If Trame refuses, Wren keeps its original watchdog and does not end a Trame scope it did not open.
Embedded runs and offscreen runs on another thread keep their existing shutdown path.
An admitted Trame deadline exits with status 124.
Keep the renderer phase on its owner, after toolkit replies and writes retire and before fonts and windows end.

Palettes, file pickers, and views detach their final writes from the interface state. Finish those writes on a
worker before releasing the profile. Wait for profile work with the native pump available, then run its
completions on the browser thread. Keep session capture before page teardown. Stop the loader and finish the previous
cookie and HSTS write before passing the final snapshot to a worker. If the final profile save fails, finish cleanup without
starting the replacement. Startup rollback and harness teardown use the ordering for the stages they made.
The relaunch gate covers Wren's persistent preferences, session, pinned tabs, cookies, HSTS, history and profile-writer files.
Include the final writes submitted during owner teardown, such as downloads and page storage. Trame owns its separate
interface memory, including the file picker's recent locations.

Stop recovery updates before capturing the final session. Keep the crash marker and snapshot until the last
session write attempt finishes. A successful retry permits a clean end only if the next start can select
`session.txt`. A refusal to remove the crash marker keeps the snapshot and blocks relaunch.
Startup rollback restores the previous recovery files without finalizing the session.

After reading the preferences and resolving instance admission, start Trame's preferences writer on a startup
worker. Keep it at the App's address. A run without a preferences path does not start a writer. Private runs
use their temporary profile. Disabling profile persistence still saves preferences to their profile.
The browser thread publishes user edits without exporting or sorting the registry.
Bind the saver to the browser loop after opening the first window and before the first save.
The saver signals when a refused batch has room or a write fails. The loop retries or reports the error even without a frame.
Keep the independent preference timer for startup refusal, failed allocation and missing native wake targets.
A notification does not confirm a write.
On shutdown, stop all preference producers and join the writer on a worker before releasing the registry.
Allow one retry of the final user layer after an earlier failure. Use the result for the relaunch gate.
An export failure leaves the previous file intact. The crash handler for this App receives only bytes from
a successful write, copied on the worker before the callback returns.
Finish the preferences writer before handling the recovery marker. A preferences failure blocks relaunch,
but does not make an older crash snapshot take precedence over a saved session.

A live profile writer only submits work. If the pool has no worker or refuses a submission, keep the latest
replacement and use the retry timer. Prepared updates keep their order. A refused submission releases the busy
slot before it schedules a retry. Shutdown cancels retry timers and gives the pending data to a worker.
If that write cannot finish, keep the pending data and the failure until the owner ends the writer.

## HTTP cache

Stop fetch producers and drain any accepted cache clear before detaching the cache. On the loop owner,
remove the profile's cache reference, close delivery, and cancel the index timer while the loop is live.
The shutdown worker owns the detached cache. Queue retired-file deletes and the final index after earlier
writes. If the owner has not adopted the startup index, leave it intact.

Disk completions can already be posted or still in flight at detach. A posted drain uses a disk ID.
After detach it cannot reach the cache. Keep the loop alive until all disk threads join, since a
publication that started before detach can still reach it. Reclaim undelivered results and waiters
without calling them. The browser's shutdown deadline still covers the worker.
