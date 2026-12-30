# Embedder runtime (`src/embed`)

`src/embed` sits at Layer 7 (between `page` and `browser`). It holds the headless browser runtime stack without any window, renderer, or toolkit UI dependency.

## Purpose

Before `src/embed`, five embedders (`browser`, `headless`, `e2e/web_harness`, `apiconformance`, and `fetch`) each initialized and tore down `host.Loop`, `net.Client`, `host.Blocking_Pool`, `fetch.Profile`, `fetch.Loader`, `page.Storage_Manager`, `page.Settings`, `page.Pages`, `base.Scope`, and the Wasm/JS runtime by hand in different orders. Harnesses drifted and leaked resources (`headless.destroy` omitted loop, client, blocking pool, loader, profile, and page shutdown).

## Design decisions

- **One pinned struct (`embed.World`) with explicit stage tracking (`Stages`).** Internal subsystems store pointers to `&w.loop`, `&w.client`, `&w.blocking`, `&w.profile`, and `&w.pages`. Therefore `world_init(&w, opts)` initializes a caller-owned `World` in place and `world_make(opts)` heap-allocates a pinned `^World`. Returning a `World` by value after initialization is refused because moving it invalidates every internal pointer.
- **Exact reverse teardown, including on partial failure.** `world_destroy` walks `w.made` in reverse dependency order (`process` scope -> blocking settle -> `storage` or the standalone service worker registry -> loop drain -> `page.pages_shutdown` -> process runtime shutdown -> `loader` -> `httpcache` -> `blocking` -> `client` -> `profile` -> `page.discard_page_tasks` -> `loop` -> `settings` -> `page.bind(nil)`). If `world_init` fails midway, it calls `world_destroy` before returning `false`.
- **Single-stage default with opt-in upgrades.** The zero `Options{}` builds a working headless page world. Callers that need a network-only stack (`fetch`, `web_harness` `.Net` tests) pass `network_only = true` and can upgrade in place via `world_enable_pages` and `world_enable_storage`.
- **Stateless `Process_Share` with `Process_Hooks`.** Multi-world processes refcount process-wide setup and teardown through an atomic `sync.Futex` word (`Process_Share`), parameterized by `Process_Hooks{on_begin, on_end, user}` instead of taking `^browser.App`. `src/embed` keeps zero package-level globals.
- **Phase 1 boundary.** Phase 1 migrates the four non-browser tool embedders (`apiconformance`, `fetch`, `e2e/web_harness`, `headless`) onto `embed.World`. Embedding `embed.World` into `browser.App` and extracting `embed.Navigation` belong to later phases.

## Loop thread and Wasmtime stack

The embedder owns the thread that initializes and drives the world. Reserve enough native stack on that
thread for the configured Wasmtime budget, the host reserve and the embedder's own frames. The world
does not create a replacement loop thread or change the process stack limit.

On Darwin, enabling pages samples the calling thread's stack bounds before runtime setup. This step
belongs to the world's loop thread and runs even when another world already started the shared runtime.
A network-only world does not need it. A Wren worker already samples its own bounds at startup.
Wasmtime still checks the remaining stack when it enters guest code.

The embed tests run the full world lifecycle on a Wren thread with the standard JavaScript stack.
Use the page worker's default reservation for both test threads. The embedding library and its tests
must remain independent of the tools that build the browser.
The test runner joins that thread at the test boundary, so its own stack reservation does not affect the tests.

## Loading a document with a persistent profile

Install a saved service worker registry before the first navigation that it must intercept. A prepared registry
with saved registrations needs a world without live registrations. An empty prepared registry can attach
storage to a world that already has registrations.

The page world indexes live documents separately from service worker registrations. A storage manager can install
its prepared index without scanning or dropping documents that are already open. Those documents remain
uncontrolled unless a worker claims them. Manager teardown clears their controllers but keeps their document
links. The world keeps its ID counter when it replaces an empty registry, so it does not reassign an old ID.
The last document releases the empty document index if no manager owns the registry. A world without
a manager shuts down its registry before releasing the loop and loader.

The site-clear test prepares the JavaScript engine on a fixture worker with the page's worker stack reservation.
Creating the fixture instance can execute Wasm, so a plain file fixture worker does not have enough stack.
A cold Wasm compile belongs to fixture setup. The startup deadline covers the stored worker's own realm and script.
Join the workers and drain their final messages before releasing the fixture's loop.

Attach the world's storage manager to the page before parsing. This queues the origin's storage read on the blocking pool.
`page.load_html` parses and adopts synchronously. Its return does not mean that the worker has published local storage.

Use `page.parse_document` for documents that run scripts with persistent storage. For input already in UTF-8, pass
`decoded_utf8 = true`. The completion callback adopts the document and starts its scripts. The page calls it only
after the storage read reaches a terminal state, so the first inline script can read and mutate the loaded area.
The host continues to drive its normal loop. A headless test can drive this loop from the test boundary with a deadline.
The web harness uses document publication to start fixture scripts when an origin read is pending. A fixture can still
close the page before publication. A direct Wasm guest has no document publication step, so its driver waits for
the storage read before instantiating the guest, including on the first visit after a storage manager restart.
An unsuccessful read also ends the wait, but the storage bindings still refuse mutations on an unavailable area.
Close the page before destroying the world. The world's storage manager flushes pending writes at shutdown.
