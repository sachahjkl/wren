# WebGL on Apple Silicon

Compile wgpu's Metal backend for Apple Silicon macOS. Request a Metal adapter
without a surface and confirm its backend before creating a device. wgpu
reports Metal adapters as integrated or discrete GPUs. Return an error for a
software-only request without probing the GPU. The Windows backend preference
does not select a backend on macOS.

Create devices on the existing GPU process threads, including the spare and
restored devices. Keep the CPU copy of the framebuffer so the toolkit does not
share a device, surface or texture with WebGL. Use wgpu's adapter features: its
Metal backend already maps WebGL's abstract depth formats to native formats.

The test binary uses the same process boundary as the browser for pixel checks.
Run those checks on macOS only with an explicit GPU opt-in. With the opt-in,
failure to create a context fails the test. The software-only rejection test
needs no GPU.

The five Metal CI checks are ignored in ordinary macOS runs. Select them explicitly
and require `WREN_WEBGL_TEST_GPU=1` before requesting Metal. Ordinary tests keep
their software-only attributes even when the opt-in is set.

The five Metal CI checks each use a private GPU process manager. Keep the
process handle from the context before destroying it. Require idle retirement
and a collected exit status of zero from that handle, within a deadline.
An exit reason or a missing PID alone does not prove a clean exit.

Idle retirement waits for the last context thread to report that it stopped
before sending Exit. Give the child the existing shutdown budget to exit on
its own. Once retirement starts, a reader EOF leaves collection to the
watcher. The watcher still kills the child if it misses the deadline.
The stalled-child check holds the command writer until the current slot clears.
It checks that no exit has been collected at that point. Then it releases the writer and requires a collected forced exit.
