# WebGL local transport on Darwin

Keep the command rings, frame slots and WebGL device in separate processes. The browser never creates a WebGL device.
Use an unnamed stream socket pair for wakeups and a separate datagram socket pair for section descriptors.
Publish each frame `Target` under the same writer lock as its descriptor. If either transfer fails, retire the channel.
The browser never accepts descriptors from the GPU process.

Darwin POSIX shared memory accepts one truncation to allocate its backing storage. Confirm that a second truncation fails
before sharing a section. Unlink the name immediately after exclusive creation, before allocation or mapping.
A process killed between those two system calls can leave an empty name. A later launch uses a new random name.
Use the kernel's rounded allocation size when checking a received descriptor. Close the descriptor after mapping in the child.
A regular file cannot supply this guarantee.

Use `posix_spawn` with close-on-exec by default. Give the child only the control section and its ends of the two sockets.
Connect standard streams to the null device. Reset effective IDs to real IDs at launch and disable core dumps before the hello.
Refuse to run the GPU process as root or with elevated credentials.
The Darwin transport does not accept a keep-rights option. These controls do not establish an App Sandbox or prevent a later
privileged exec. macOS has no public equivalent to Linux's `PR_SET_NO_NEW_PRIVS` for this launch path.

The child's death watch registers with kqueue before the hello and checks the parent PID on both sides of registration.
The watch runs independently of the command reader and driver threads. It exits the process immediately when the parent dies.
This still requires the child to run. Darwin provides no public kernel kill-on-parent-exit facility for a stopped child.
The browser owns the child PID until it reaps it. Shutdown wakes the reader even if a copy of the peer socket remains open.

The current browser ABI can wait synchronously in `getContext`, render calls and queries. Keep Darwin context creation
and process warmup off the main thread. A canvas with a context cannot transfer to another thread. The window integration
needs a worker design before it can enable these synchronous calls there.
Transport tests use their own child role and sections. They never enter a renderer or open a window.

## Dedicated worker page check

Use a local page to start a dedicated JavaScript worker. Only the worker creates the OffscreenCanvas WebGL context,
so no synchronous WebGL call runs on the browser main thread. A successful check needs both the worker's RGBA
readback and a new GPU child reported by the browser. The browser starts without GPU warmup.
Register the scenario only with `WREN_WEBGL_TEST_GPU=1`: it uses Metal on Darwin or software Vulkan on Linux.
Keep the context in the worker until it closes. Shorten idle retirement in the test profile.
After the worker closes, require a collected zero status for the same GPU PID and start number within a deadline.
Clearing the current GPU process only removes it from admission. The watcher can still be waiting for that process to exit.
Publish the actual collection result from the idle shutdown path after sending Exit and before forced cleanup.
Keep one record, ordered by start number. A writer marks the record unavailable before changing the PID and status.
Statistics accept a sample only if its start number stayed the same. The reader needs no lock or operating system call.

Check the JSON channel in a separate headless browser with a throwaway profile. Drive the same local worker page
through the channel. The typed client accepts the collected exit as a unit: an absent or invalid field leaves no
sample and gives status −1. Zero is the success value. The GPU start number distinguishes two
successive children even if the operating system reuses a PID.
