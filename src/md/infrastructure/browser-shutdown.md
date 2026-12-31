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

A wake can cover several replies. The shutdown fixture waits for the task pool to settle and checks
publication in each queue without draining it. This keeps replies pending even when an earlier post
already woke the window.

On intermediate close, rebind Setup before closing the old State's post queue. A refused rebind leaves
the old State and its post queue live. Setup's jobs and retired watches can still borrow Wren's choices
and file types after the modal closes. Keep those values through the worker's finish.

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
A worker borrows only the work that can run off that thread. On Darwin, AppKit can run native completions while
the worker runs. It cannot run another browser build. A refused worker or an expired wait cannot authorize freeing
the borrowed state. Wren's watchdog still covers the full production shutdown.

Palettes, file pickers, and views detach their final writes from the interface state. Finish those writes on a
worker before releasing the profile. On Darwin, wait for the profile pool with the native pump available, then run
its completions on the browser thread. Startup rollback and harness teardown use the ordering for the stages they made.

## HTTP cache

Stop fetch producers and drain any accepted cache clear before detaching the cache. On the loop owner,
remove the profile's cache reference, close delivery, and cancel the index timer while the loop is live.
The shutdown worker owns the detached cache. Queue retired-file deletes and the final index after earlier
writes. If the owner has not adopted the startup index, leave it intact.

Disk completions can already be posted or still in flight at detach. A posted drain uses a disk ID.
After detach it cannot reach the cache. Keep the loop alive until all disk threads join, since a
publication that started before detach can still reach it. Reclaim undelivered results and waiters
without calling them. The browser's shutdown deadline still covers the worker.
