# The JavaScript engine

## Browser guest

The browser builds the Odin glue in `native/js/odin` with the Odin engine and QuickJS interface in
`native/js/odin_deps`. Wren runs the resulting wasm32 guest inside Wasmtime. The sandbox separates the
browser host from web code. The native Formula packages do not supply this image.

`src/tools/buildjs` builds the image. `src/tools/jsengine` prepares the initial realm and precompiles the
image for startup. `src/wasm` owns the instances and their limits. `src/js` loads the image and manages
realms and JIT configuration.

The development override `WREN_JS_CODE` is read on a startup worker before any realm can borrow it.
The shared page runtime owns those bytes. The last user releases them after the read-ahead and Wasmtime stop.
If Wasmtime leaves an active compile to process exit, keep its borrowed bytes alive.
Clear the override and its once guard on a clean shutdown so a restart reads the file again.
Embedded code stays owned by the executable. Both sources use the same Wasmtime checks.

Page tests that exchange objects with Wasm callbacks must use the process allocator before
creating the page fixture. A callback can create a DOM attribute or a queued task that the
test later frees. The test runner restores its own context before cleanup. Restore the process
allocator for shutdown, release the pages before the runtime, then check the allocation counters.
An earlier test can leave the shared runtime alive. Shutting it down can decrease the live count.

## Native C API verification

`src/tools/jscapi_check` runs the QuickJS C API in `src/jscapi` against Wren's Formula runtime in
`src/jsrt`. It calls the Formula aliases and exercises native callbacks. It does not link the C export
forwarders or run the Odin guest.

The C API stores cell pointers in 32 bits. The check owns an arena below 4 GiB until the runtime and
its callbacks finish. A direct run reports failure if it cannot reserve that arena.
The Linux test plan records an explicit skip if the process cannot get a low heap.
Run the check again on each selection because address availability can change between processes.
The Darwin ARM64 object checks portability only. Its default process reserves the low 4 GiB.

Cell types put the cell header first. Projecting a pointer to that header keeps the address and
preserves nil. For native embedders that use the runtime's own cell block, keep the virtual-memory
owner until teardown so commits and release refer to the same reservation.

Release host buffer cache and snapshot storage after the runtime finalizes its buffers. The check reads a
shared buffer range large enough to allocate snapshot storage outside the cell pool. This lets the final
heap check detect a missing snapshot release even after teardown frees the entire cell pool.
Bound each job drain because a job can enqueue itself and keep the queue nonempty.
