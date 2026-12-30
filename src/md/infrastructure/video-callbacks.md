# Video frame callbacks

The public handle belongs to one video element. A guest slot belongs to one Wasm instance.
The host resolves the public handle against the video's queues and releases the slot in the registering instance.
This keeps cancellation correct even when another realm cancels the request.

The frame takes the pending queue. Keep that batch visible to cancellation until each callback starts.
Remove the host reference before dispatch or release so the guest can reuse the slot immediately.
New requests wait for the next picture. Release queued slots if the video document goes away.
If the registering realm also closes, its Wasm instance already owns the remaining cleanup.

Run the page fixture with the process allocator. A Wasm host call can remove a frame and close its page
synchronously, freeing document state that the test driver allocated before dispatch.
The driver and the host call must use the same allocator.
Keep that allocator with the test's shared page state so the test runner can clean up after the driver returns.
In page-guard runs, write the registered test name before fixture setup and after cleanup.
The runner's final count cannot identify a test if an access violation ends the process.

The glue marks its callback table index to opt in to the guest slot release protocol.
The host strips the flag before dispatch. Cleanup calls a separate guest export that runs no script.
Keep this protocol private to the engine pair. Other Wasm guests only receive presentation callbacks.
