# Wasmtime on Darwin

## Shipped code

The Apple Silicon tool and browser link the same ARM64 Wasmtime archive. Build it for
`aarch64-apple-darwin` with the macOS 13 deployment minimum. Cranelift enables its host architecture,
so no cross-architecture compiler feature is needed. The guest remains WebAssembly.

Select `aarch64-apple-darwin` explicitly when producing baseline shipped code. Wasmtime's
`Module::new` requires the engine target to match its host. The serialized module uses Wasmtime's
ELF container even on macOS. Its metadata records the target and Wasmtime checks the operating
system, architecture, CPU features and configuration before publishing executable code.
Keep the image digest, packed image digest and Wren configuration checks in front of deserialization.
Feed deserialization only embedded build products or code authenticated by the existing cache.
If Wasmtime refuses shipped code, use the existing authenticated cache or compile the verified Wasm image.

Start the baseline round-trip test with a fresh runtime and no disk cache. Earlier tests can leave
compiled modules and counters in the process. Configuring an active runtime does not reset either.
Require one shipped hit, no refusals, no memory or disk hits, and no runtime compilations.
The fixture's build-time compilation does not count as a runtime compilation.

Both deserialization and compilation use Wasmtime's executable memory publisher.
Wasmtime 49.0.3 clears the instruction cache and changes its writable code pages to read-execute with
`mprotect`. This path does not use `MAP_JIT`. An ordinary native test can exercise this path.
Hardened Runtime signing is a separate release requirement: the `allow-jit` entitlement alone covers
`MAP_JIT` and does not qualify this publisher. Do not mask an executable-memory failure with another
loader or a weaker signing policy.

## Native stack

Wasmtime's machine code runs on the calling thread. Its configured stack budget and Wren's host reserve must
both fit below the current frame. The guest's stack in linear memory does not count towards this check.

The browser and jsengine sample the process main stack with `host.main_stack_ensure()` before running Wasm.
The page test fixture samples the test runner's main stack before JavaScript setup. The runner links that
stack with the same reservation as the browser.
The host worker entry samples its own stack before it calls a task. Wasmtime callbacks run on the calling
thread and use the same cached interval. The Wasm call path does not query pthreads, change stack sizes,
or fill an empty cache. A thread outside these startup paths has no Wasm budget.

Compare a worker's cached interval with the pthread bounds from inside that worker. The reservation must
cover the request. Darwin can round the request up to a VM page and report an extra 12 KiB on Apple Silicon
to place the pthread structure on the same page as the top of the stack.

Check that the frame lies within the cached Darwin interval before subtracting its low address. Missing or
invalid bounds give zero bytes. Check outermost Wren instance calls and both user-store entry points that
can execute guest code, including a module's start function. A nested call on the same Wren instance
keeps Wasmtime's outer stack limit. A user-store call can cross stores, so it checks the remaining native
stack again inside a host callback.

Qualify the Darwin object as ARM64 and check the stack rules on a native runner with ordinary test stacks.
An object build alone cannot verify the libSystem bounds or the Wasmtime call transition.
