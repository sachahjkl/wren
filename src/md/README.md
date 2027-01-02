# Wren: intent

This folder records why Wren is built as it is: the purpose of a module or a feature, the decisions, the alternatives
that were refused and why. It follows <https://srcmd.org>. Change the intent first, then the code and the tests.

## Overview

Wren is a web browser in Formula. WebAssembly is its only execution engine: the JavaScript engine is Odin compiled to
Wasm, run by Wasmtime. The window, the widgets, the settings, the install and the log come from trame
(`ext/trame`). Wren keeps only what a browser needs that the toolkit does not give.

## Subtleties

- **Browser chrome.** Carry the compact geometry of the tab strip into navigation and settings.
  Keep the address distinct from commands. The page owns its own fonts and colours.
  Preload Trame's embedded monospace face with the other interface fonts. Give it to the standard settings as the
  default for every window, including the status bar and developer tools, so an explicit preference still wins.
  The first window starts without a source state. A new browser window takes prepared face IDs from a live browser
  window. A detached view takes them from its owner. All use the same font registry, which keeps the faces alive.
  Pass the source only during initialization so the first build can use the DirectWrite preview face. Trame prepares
  missing faces on a worker once the interface thread has started building.
  Group tab settings by placement, closing and recovery. Preview a fixed sample of related tabs
  with the same typed settings as the tab bar. This keeps the preview in sync without reading real titles or walking the tab list.

- **Keep the page UI family separate from the chrome.** The home page requests CSS `system-ui` at
  regular and bold weights. The default preference passes the same `system-ui` role to Trame on
  all systems, including Windows. Keep web fonts and explicit families in cascade order.
  Keep the serif default for unstyled pages.
  Let Trame cache each system family request, including misses. Try a family alias only after a miss.
  Warm the configured UI family with the other generic families on the font worker at both weights.
  The chrome requests the system role on Windows and Segoe UI by name on Linux.
  On macOS, or if the system lookup fails, the chrome uses the embedded UI face.
  If the font worker cannot start, load only embedded chrome fonts.
  Resolve the configured emoji path on the startup worker. A Web layout samples the published emoji face along with
  the tab's web-font count before measuring. A later layout can then replace provisional metrics after delivery.
  Do not use the shared text-cache epoch for this: cache maintenance does not change font metrics.

- **Measure emphasis placement with a known glyph.** Roboto lacks U+25E6. A system font can render the open dot
  too lightly for the pixel test. Load the embedded monospace font as a web font for the left column only.

- **Report shutdown waits without a stack reader.** Each joined thread has one owner. Keep its caller location
  with the thread so simultaneous joins cannot overwrite each other. Copy names and the current step under their
  respective locks. Write the wait sites directly to standard error on forced exit because the logger can lag.
  On Darwin, raise the teardown thread to user-initiated QoS only if its requested class is lower.
  A refused QoS change leaves the thread alone. End the process through libSystem's immediate exit so pending
  flushes and exit handlers cannot wait for the stuck thread.

- **Use the Darwin stack that the system reserved.** Wren starts joinable workers through Formula's thread library.
  If the system rejects an explicit stack request, return failure without starting a worker.
  An unspecified request uses Formula's default.
  Keep the caller's context and give each worker its own temporary arena.
  Use the standard Darwin bindings for best-effort QoS changes. The native join supplies priority inheritance.
  Link executables that run Wasm on the main thread with room for the guest budget and host reserve.
  Sample the libSystem bounds in the executable entry point before guest setup or the event loop.
  WPT keeps guest setup and execution on its existing child worker. Host workers sample their bounds before the callback.
  Read only the cached bounds at Wasmtime entry. An unsampled or invalid interval gives no stack budget.
  Worker tests compare the cached interval with libSystem and allow its page rounding and arm64 pthread offset.

- **Keep host names separate from guest names.** Bindgen gives mixed-case Formula host procedures an
  `api_host_` name. The WIDL import names and JavaScript properties keep their spelling. Use a WIDL
  `Host` attribute when two guest names map to the same Formula name.

- **Status bar lists.** The HUD and the token editor share the same names. Position identifies an occurrence:
  the order and repeated values matter. Keep unknown entries from the profile, but reject unknown additions.
  Only accepted batches and removals change the preference. A draft can be incomplete or under IME composition.
  Trame shows only the last three tokens. Expand the details to edit the complete string and reorder earlier entries.

- **Trame selects Formula.** Pin the same Trame revision in Nix and the submodule so local builds and Nix use
  the same compiler and native libraries. Select literal archive paths at compile time for each target.
  Keep foreign blocks anonymous when the library declaration is inside a target branch. Formula resolves
  named blocks against file-level declarations. Forward the caller's source location through allocator callbacks
  so allocation reports identify the original call.
  The same allocator ABI applies to test trackers and the JavaScript engine. Native callbacks without
  a Formula caller pass an empty source location. Keep profiler and poisoned-memory builds on the same
  foreign declaration rules as the default build.
- **Interpose the Linux heap at the ELF link.** Formula imports `free` and `realloc` for the runtime.
  Export Wren's hooks under separate names so Formula can emit the object without a symbol collision.
  In a poison build, alias the heap symbols to the hooks and export both aliases in the executable's
  dynamic symbol table. Linker wrapping would only redirect references from objects in the link.
  The dynamic aliases also intercept calls that shared libraries resolve through the loader.
  Keep the hooks' calls to glibc's `__libc_*` entries so quarantine eviction bypasses interposition.
- **Keep docked developer tools visible.** A single view needs a permanent header for its controls.
  Rendering comparisons need the same glyphs on both paths. Finish queued raster jobs after warming
  the atlas, including after a reset, before comparing pictures with direct drawing.
  A retained fragment can request glyphs that direct drawing culls. Wait until it replays without
  recording before measuring invalidation from a paint change.
- **Walk computed styles with Formula type descriptors.** Keep exact type IDs for CSS-specific animation rules.
  Use the descriptor shape for structural comparison, cloning and interpolation. Follow field and element type IDs
  for nested values. Keep declaration order for keyword tables whose entries store enum indices.
- **Track imports in code.** A source sample in a raw string can name a different collection.
  Only import directives in the enclosing source affect the test cache.
- **Match Unicode case exceptions within one source line.** The allowlist keeps the source path and a contiguous
  sequence of Formula tokens. Formatting can change spacing between tokens. Token text, including literals, stays exact.
- **Check ownership by source name.** Use Formula's identifier spelling in the globals list. Alignment escapes
  inside an identifier do not give it a new owner. Keep stale names and unclassified state as errors.
- **Check direct writes by call.** Ignore comments and literals. Inspect only the flags argument of each
  `os.open`. Count the call if its flags are not visibly read-only. Record why each write bypasses the profile writer.
- **Check the visible interface.** At fractional scale the dock and page share a physical pixel
  boundary. The resize band belongs to the window outside the visible menu. Escape dismisses one
  level at a time. A blinking caret must not restart status bar layout.
  Check the status width after layout, while its change can still schedule the next frame.
  Aim cursor tests inside a rendered fragment. When a link wraps, the centre of its bounding rectangle can hit the paragraph.
  Each browser thread needs the same stack as the main thread for Wasm calls.
  A paint signature depends on the fields of a space key and a colour, never on structure padding.
  A refresh can construct equal values in different storage. Reuse their pictures and effects.
- **Diagnose Linux timeouts before stopping the process.** Capture each thread's state and kernel
  wait channel while the process still exists. A timeout alone cannot distinguish a lock from disk I/O.
- **Bound overlap in the hosted Linux checks.** Keep two compile or test slots and one lint slot.
  Keep the same test selection and deadlines. Log free disk blocks and inodes, process limits and
  cgroup counters at the start and on shell exit. An abrupt runner shutdown can prevent the final sample.
- **Keep CDP evaluations tied to their first document and deadline.** Both evaluation methods use the same
  deferred control operation. A WebSocket close cancels its operations. Replacing a document cancels its evaluations.
  Time spent waiting for storage and the inline script counts against the original deadline, including for promises.
  Test this over an upgraded loopback socket. Gate the storage worker and document body separately so early
  evaluation cannot pass by chance. Match the replies to their wire request IDs.
- **Wait at the test boundary.** Use a publication signal for a worker result and socket or pipe readiness for I/O.
  Keep the deadline on the test driver. A child that deliberately stalls waits until the watchdog or the parent
  ends it. On timeout, capture diagnostics, terminate the child and collect its status before the runner exits.
  The title fixture signals after its worker cleans up. Audio fixtures signal when an output accepts a quantum
  or changes state. A scheduled source signals graph progress even after the renderer switches to clocked silence.
  Give each scenario its registered name. A watchdog child must select that same scenario under both the
  Wren runner (`-tests:`) and the Formula runner (`FORMULA_TEST_FILTER`). An empty selection runs unrelated tests.
  Keep TCP probe connections nonblocking so they share the deadline for the condition they observe.
  Withhold TCP loop callbacks while testing a full inbox or a queued callback from an old transport.

- **A site clear in the JavaScript scenario follows the browser's completion order.** Keep the page and its storage
  manager alive while IndexedDB aborts blocked requests, closes connections and deletes its journal.
  A rejected request can finish on the submitting worker. Publish completion to the test loop with an atomic store.
  Clear the
  other disk stores on the blocking pool with the same page state bound. Remove registrations on the loop
  before replying to the script. This request excludes the local and session storage handled by
  `storage_clear_live`. Keep the original connection open until the clear:
  a blocked upgrade gives the test a pending request without relying on the order of timers.
  Check for a removed cache and file after the reply so an IndexedDB-only clear cannot pass.

- **Keep the browser child's crash output.** A lost remote connection does not identify a fault.
  Write standard error to a file so the child can report a crash even when the test stopped reading.
  Keep the file when the scenario fails, after the child has exited.
- **Preserve the guest's libm contract.** The Wasm engine calls C pow for JavaScript exponentiation.
  Formula's math.pow loses the sign of negative zero and rejects fractional powers of negative infinity.
  Use the host C runtime for this import.
- **Trame is a read-only input.** Nix supplies the same store path to the bootstrap compiler and the
  Formula commands that Wren starts. Cargo reads both Trame manifests even when a feature is off.
  Keep the relative paths in Wren's manifest: Nix supplies links in its private build tree.
  For local builds, stage the same layout under build from the inputs of the native stamp.
  This keeps Formula and Rust on one checkout without requiring Windows link privileges.
  Wren owns all outputs, including Agility and WARP. Fetch them before planning tests:
  Trame only adds the absolute Agility path to a compile command when the file exists.
  Formula resolves imports through collections, but resolves `#load` against the source file. Pass an
  absolute root for the toolkit's licence texts when using a different checkout or the Nix store.
  A build that uses a separate Lexbor checkout also passes its absolute root for the embedded licence texts.
- **Windows strings.** Use Trame's UTF-16 conversions at Win32 boundaries. A wide string needs a terminator;
  a counted buffer excludes it. Keep each buffer alive until the last native call that uses it.
- **Wait for concurrent cache users.** Destroying a thread handle does not wait for the worker. Join all
  workers before inspecting cache counters or releasing the shared module. The cache test runs a small
  addition on standard worker stacks. Give it a Wasm stack budget that fits those stacks. If a worker
  misses the start deadline, release the others before joining them and reporting the failure.
- **Keep security-key prompts off the frame's lock path.** The ceremony sends an owned snapshot when a prompt changes.
  The Vault checks PRF support on a worker before asking its helper for passkey options.
  Closing the dialog drops an outstanding capability result.
  The frame submits the answer to a worker. That worker checks the prompt number before using the answer.
  The Vault and the ceremony task each own a reference to the operation. Shutdown can drop the Vault's reference
  after a bounded wait. The task releases its reference even if the window closes before it receives the result.
- **Keep file permission replies in order.** If the file store is busy, the first answer waits for the next frame.
  The page receives the result after the store records the permission.
- **Resolve Downloads with the profile.** The preferences worker reads the system folder before the first window.
  Keep the path with the profile, since the download list can end first. A test pool needs no system folder.
- **Keep fixture files off the window thread.** The test runner reuses a thread after it has built a window.
  At test boundaries a file worker borrows its inputs until it returns. Only the test driver waits for it.
  During the test, use the browser's regular pool for profile writes and drain it before checking the saved file.
- **Save the session before closing the writer.** Queue the final session and preferences while the pool still accepts work.
  At shutdown, finish the previous cookie and HSTS write before handing over the final snapshot.
  Remove recovery files only after the final writes finish. A worker can borrow state exclusively outside the event loop.
- **Load palette history during window setup.** The first frame can register palette sources without opening the history file.
- **Use the frame clock in history and download views.** Date headings, delete ranges, tree tooltips,
  download speeds and file check intervals use the wall time sampled before the build.
- **Keep preference effects outside the build.** The registry changes immediately. The browser applies
  blocker changes after the overlays because they can release requests or start timers. Headless tools
  apply them immediately. Schedule the profile write after the overlays, or immediately outside a build.
  A blocking watcher traps at entry, even when its first branch skips the work. Keep typed reads
  synchronous and read WREN_LATENCY once at startup. After overlays, read the latest settings for
  network, cache, page styles, history eviction and new tab art. Never retain a preference string.
  Nested chrome leaves engine changes to the shell until the page returns. Cancel queued effects
  before releasing their owners. Apply each group once per build. Refresh page limits before trimming tab history.
  Art can start or cancel a request, so nested edits wait for the same shell action as history.
  Track the queued action separately from its groups. Removing the last group during teardown leaves
  the action in the queue. A later edit can reuse it without posting a second action.
- **Route extension popup input before the browser chrome.** A chrome frame can poll while a document runs.
  Keep the popup window's pointer and keyboard events in order for the next full frame. An outside press must
  reach popup dismissal before it acts on the chrome or the page. A press on the action button can still toggle
  the popup. Only the full frame can deliver input to the popup document or close its page scope.
- **Size developer tools for the current split.** Trame reports the previous layout. Use a fixed stack width
  or a fixed zone width for vertically arranged stacks. A horizontal stack cannot count its later siblings
  during the build. Leave its flexible width to layout.
- **Publish address suggestions from owned snapshots.** Copy a bounded batch of changed source data per loop turn.
  Keep the live history, bookmarks and tabs on the loop. Give the worker a complete snapshot before it builds or searches.
  The worker ranks top sites in one pass. The interface receives only the rows it can show.
  A request belongs to one field and tab. A newer request, a closed window or a replaced source invalidates its result.
  Track the request before the popup opens so the first top sites can open it.
  Keep Ctrl+Down and Ctrl+Up on the pending request until the worker identifies the keyword engine.
  If Enter follows, apply the engine change before opening the search row. Cancelling the request discards both actions.
  A load wait for that tab must not accept the previous document while Enter awaits the worker.
  Suggestions alone never delay this wait. Only document state drives load events, so cancellation emits no event.
  A later accepted navigation in the same tab supersedes Enter, even if the worker has already posted its answer.
  The view borrows the request. Cancellation severs both links. The queue or job retains ownership until it releases the request.
  Prepare an address deletion on the worker. Replace the history only if its revision still matches.
  At shutdown, give the worker exclusive ownership of the history to finish deletions that the user already requested.
- **Publish the current tab mute.** A worker holds the player while it applies the requested mute.
  If the user changes it again while the worker runs, the worker applies the latest value before it releases the player.
- **Keep memory diagnostics out of frame callbacks.** In check builds, publish allocations,
  resizes and frees in one order across threads. Claim the old address before touching its data or heap
  metadata. Keep release marks outside the heap blocks until the allocator returns the address again.
  The queue and quarantine both lose entries, so neither can reject a stale resize synchronously.
  A double free publishes the address to the crash handler before trapping. Writing to stderr in the
  allocator can block the frame. A stale resize returns Invalid_Pointer and queues one bad free.
  Poison old bytes before returning. Only the consumer
  admits them to quarantine, so the heap cannot reuse an address before the tracker sees its release.
  Drain published records under the tracker lock before reading counters or taking a snapshot.
  Diagnostic records use the underlying heap to avoid tracking the tracker itself. The browser and the
  scenario runner own the worker for their run. Join it after the producers stop. Other callers drain
  their events when they read a snapshot or report.
  The Linux poisoned layout and style test executables also own the worker for their run.
  Released arena blocks wait in an unbounded queue before they reach the bounded quarantine.
  Start the worker before the tests. On normal process exit, join it, drain the queue, and check the quarantine.
  Only these test builds enable the process hooks.
  Windows uses the same queue for the tracker and poisoned arenas. In page-guard mode, decommit a
  guarded block before publishing its release so the next access faults, even if the worker has not run.
  In the normal poison mode, the worker adds releases from the Formula allocator to the quarantine.
  The Windows native heap hooks still cover allocations that never pass through the Formula allocator.
  Darwin poisons only blocks issued by Wren's allocator, including arena chunks.
  Use the Formula heap for aligned storage and keep the block size in the address record.
  The claim rejects an unknown address before a release can read it or alter its bytes.
  Use the queue on Darwin even when tracking is off, so release checks and quarantine still work.
  Scan quarantined blocks while holding the quarantine lock. Copy the evidence before unlocking
  because a native free can evict and release the block before the report is written.

- **Keep arena ownership explicit.** A growing arena has one user at a time. A worker can hand it to the
  interface after finishing its work. A poisoned arena must detect overlapping use instead of waiting for
  another thread. Hold the ownership check through a shrink or through release of the chunk list.
  If the chunk list cannot grow, release the new chunk before returning the allocation error.
  Waiting hides an ownership error in the normal build and makes frame callbacks blocking.

- **Admit blocking work on the worker.** The submitter publishes an owned job without taking the pool lock.
  Workers reverse each published batch so they take jobs in publication order. The batch needs no second allocation.
  Close admission before discarding jobs that have not started. A rejected job takes the same disposal path.
  One idle worker checks for new submissions. Before it runs a job, it gives another idle worker the chance to check.
- **Restore a crash backup once per request.** The worker owns its path and result. The loop applies the result
  only if the request still belongs to the window that asked for it. Dismissing the bar cancels the result.
  The actions that change tabs run after the interface builds its page and overlays.
- **Retain detached font cascades until the readers stop.** Dropping an owner removes its resolution entries.
  Cascades tracked by a shared web face stay subject to the web face cache limit.
- **Read decoder statistics without waiting.** A frame keeps the last complete decoder sample if a worker
  holds the decoder lock. Page image counts do not need that lock.
- **Cancel SVG font discovery at the file boundary.** A withdrawn decode must not start discovery.
  Once discovery starts, only shutdown of its owning decoder pool stops it. A replacement can use the completed database.
  Windows keeps one discovery attempt at a time. If shutdown interrupts it, discard the partial database and let another reader retry.
  Keep the system and user directory order. Resolve links to avoid duplicate fonts and directory cycles.
  Open ordinary directories even if their canonical paths are unavailable.
  A waiting request can stop without interrupting discovery. After acquiring the database, check the individual request
  before usvg can open files for font fallback. A nested SVG reports cancellation to the outer parse.
  Do not cache a cancelled parse as an error or keep a tree with a cancelled image. Keep a complete, validated tree
  even if the request has been withdrawn.
  Check again after acquiring the document and before rasterization, even when the blob already has a parsed document.
  The Windows package check must observe a real file load, cancellation of the same discovery and a clean process exit.
  Finishing discovery before the quit request gives no evidence that the worker saw shutdown. A second process checks both SVG labels.
- **Resolve download handlers on a worker.** The menu uses the answer for its current file only.
  Read the system's download folder before the first window uses it.
- **Keep site data requests in order.** A worker reads the disk and clears the disk-backed stores.
  The loop owns the live storage areas, service workers and cookies. Hold their manager until the last job finishes.
  Update the inventory's counts with each area, registration and HTTP cache entry change.
  Use the same host links for attribution and removal. A full HTTP clear transfers the inventory root
  with the old tables. The worker releases that root after detachment. Earlier snapshots keep their own references.
  Retain immutable roots at the head of the queue. The worker must not borrow the maps, entries or pages of the loop.
  The worker merges the disk and live counts, selects clear keys, and builds and parses the filtered, sorted site document.
  Refuse an incomplete disk inventory if a row cannot be allocated.
  Free a rejected result on a worker because its tree can contain the whole inventory.
  Read the inventory again after a clear. An empty loaded area masks a pending disk write in both reads.
  Keep the translation calls in Wren. Capture the page strings together on the loop.
  Apply a page result only to the same tab and document that requested it.
  Reset and checkpoint restore share this queue when they clear data. Keep the selected checkpoint alive while its request waits.
  Apply the remaining reset or restore effects in the original window only after the clear succeeds.
  Cancellation detaches the remote reply. An active worker keeps its request and profile until it returns.
  Bound the number of outstanding IndexedDB clears and live areas changed per loop turn.
  The loop owns each live storage sweep and selection capture. A continuation uses one link in its request.
  Queuing that link never waits for a worker's post lock. Detach the list before running callbacks.
  A callback can reuse its link for the next turn. Shutdown drains these links along with worker replies.
  If a worker holds the post lock, retry on the next turn before running timers. This preserves post order.
  The last IndexedDB reply can run on either thread. On the loop, schedule its continuation in the request.
  Only a worker posts across threads. Detach an expired request from its client before releasing the last reference.
  If a request retained a view or built a document, its disposal worker owns the arena through destruction.
  Recheck the window and deadline before each continuation. Cancellation leaves completed deletions in place.
  A restore uses the same keys as a clear. Include live registrations even when the origin has no files.
  Retire registrations and access decisions before the profile clear. Keep the current cookies and local storage
  until the HTTP cache acknowledges the clear. Then install the prepared cookies and the new storage generation together.
  Once committed, finish the storage sweep even if the caller disconnects. The next request waits for the sweep.
  At the head of the queue, a named save captures the original window and the boundary of the local storage journal.
  A site button can capture immutable roots and submit a read during the interface build.
  Defer a missing tab or refused read to the next turn. Completing a request can send replies or start another clear.
  Keep those operations and remote snapshots outside the build.
  The writer retains the base and ordered mutations for each path until the disk represents them.
  During the read, the loop holds back newer writes. Already submitted writes can finish.
  The worker replays only the captured mutations and reads disk only for paths without a captured journal.
  An empty journal result hides its disk file. A failed read leaves the previous checkpoint in place.
  At the same capture point, retain the cookie jar's immutable view. Autosave retains the same type of view.
  The jar copies only shared blocks on a mutation. Workers never borrow the mutable jar or its site counts.
  Prepare the restored site counts on a worker. Swap in the prepared cookies only after the clear succeeds.
  The checkpoint keeps its view even after a restore. Clear, replacement and cancellation retire cookie data
  for the storage pool. If the pool refuses the work, keep the retired data for the next submission or shutdown.
  For a host clear, filter a retained cookie view and prepare the remaining site counts on the storage pool.
  Publish only if the retained root still identifies the current jar. If it changed, prepare from the new root.
  This keeps intervening cookie mutations and never gives the worker access to the mutable jar.
  Index HTTP entries by response host and top-level host at insertion. A clear hides its selected generation
  from requests immediately. Detach a host in bounded loop turns and a full cache by swapping its indexes.
  Hand detached storage to the cache writer or storage pool. The writer deletes by file serial so a later
  response with the same key survives.
  Keep the site request active until the cache worker completes and the loop delivers the result.
  The initial checkpoint needs no disk request.
  Statistics use the same queue for the disk inventory and system measurements.
  Count live storage from its metadata without sorting the inventory on the loop.
  Clear one storage key through its live links. Link Session areas by storage key and tab.
  Detach their contents before disposal so synchronous reads see the clear immediately.
  Remove both links and the inventory entry before retiring a closed tab's area.
  The same removal advances the restore cursor if it points to that area.
  A site clear can use a fixed budget for one key across turns. Unlinking advances any saved cursor.
  Cancellation releases the key and leaves only the notices for changes already applied.
  Link each storage-access decision to both sites. Deleting either endpoint removes the same decision.
  Keep service worker registrations and document notices addressable by storage key.
  Restore clears registrations through the same inventory keys, including origins with only a service worker.
  A controlled document holds its registration. Unregister stops new control and releases the registration after its last client leaves.
  Send individual registration records to the profile writer. Rebuild the saved registry on a worker.
  Sample and reset the requested window on the loop. A statistics request does not count as a pending operation.
  Clear all Cache API caches for one key under the store lock. Queue their body deletions in the same order as writes.
- **Prepare Web Storage before document scripts run.** Resolve the same key that the storage bindings will use.
  Keep that area pinned while the document lives. A third-party document can open an inherited blank window
  synchronously and can switch to its unpartitioned key. Prepare both keys for that document.
  Start the file read when the embedder connects. Let the HTML parser proceed independently.
  Wait to deliver the parsed document, including its extension scripts, until the reads finish.
  A worker reads and indexes each file. The loop takes ownership of the index and its backing bytes.
  Treat a missing file as an empty area. A read or admission failure leaves storage unavailable.
  An authoritative clear or restore takes precedence over an outstanding read.
  JavaScript updates the live area before it returns. The loop gives the writer an ordered list of owned mutations.
  The worker applies the mutations to a separate image and writes WLS1 through the profile writer.
  A clear or restore replaces the worker's base image. A retry keeps the prepared bytes, so it cannot replay a
  mutation against its own output. Keep an unpinned area until its last write succeeds.
  Prepare restored images and their indexes before the restore changes profile data.
  Keep the live area handles because other windows and pending loads can still hold them.
  At commit, advance the storage generation. A document installs the prepared area on first access if the batch
  has not reached it. Queue its replacement write before later mutations. Batches retire the old contents.
  A pending document result belongs to one page and navigation. Closing or replacing it cancels delivery.
  The shell attaches the window at response headers. When storage is loading, queue external evaluation
  until the storage reads and the initial document delivery finish. Let delivery start the document scripts first.
  Keep the original window, tab, document, deadline and promise option. A lost target or client cancels the request.
  A failed storage read still lets JavaScript report that storage is unavailable.
- **URLPattern capture names.** A generated numeric name borrows its formatting buffer until the parser
  copies it into the part. Keep that buffer in scope through the copy.
- **Publish the public suffix table at process startup.** The immutable table is ready before the first
  request or frame. Lookups never wait for initialization on another thread.
- **Keep the quick engine separate.** Formula needs a literal path for `#load`. Select the image and its
  precompiled code from the same directory so a quick build cannot embed a release engine.

- **Build the macOS tool and Lexbor before the browser.** The Apple Silicon tool checks and rebuilds its own
  package through Trame, then builds Lexbor and Wren's C shims with the same architecture and SDK floor.
  Keep the macOS command table separate. Build the public disk image from the release channel and the release native archive.
  Only the private Finder build uses the development channel and the diagnostic connection.
  The development channel accepts demonstration licences. A public package must reject that channel and any version label.
  Check the copied executable's version in the private installation. Require the amber logo and release colours on its home page.
  A matching source version alone cannot distinguish the two channels.
  The host target does not determine the target of a guest module: the JavaScript engine stays
  `freestanding_wasm32`. Its snapshot and Wasmtime machine code are separate build products.

- **Wren is a thin layer over the toolkit.** If the toolkit has a system, Wren uses it. If it lacks an option that Wren
  needs, the toolkit gets the option; Wren does not keep its own copy.
- **The designs written before this folder** are in `docs/`, which the documentation site publishes:
  [architecture](../../docs/architecture.md) (the design rules and the security model),
  [portability](../../docs/portability.md), [testing](../../docs/testing.md), and one file per feature.
  A new design goes in this folder.
- **Keep Trame imports independent of the checkout path.** Formula resolves `trame:` and `vendor:` through
  their collections. Wren's own packages use the `wb:` collection.
- **Validate Trame candidates in an isolated checkout.** Trame prepares the checkout and selects the compiler.
  Wren owns the build and test commands because they depend on its collections and JavaScript image.
  For downstream tests, the adapter captures the candidate commit before building and passes it only to `test_all`.
  The lint compares the lock with Wren's recorded gitlink and checks the toolkit checkout against that candidate.
  Ordinary, CI, views and coordinate runs compare the lock with the toolkit checkout.
  Require a nonempty image even for a build check. Without it, the Linux runner silently skips engine suites.
  The checkout disappears after a failure. Read only the last 2 KiB of each dependency log before cleanup.
  This keeps the final diagnostics in the shared report and bounds memory and I/O even for large compiler logs.
- **Publish all three platforms together.** Windows and Apple Silicon follow GitHub's latest release. Keep the previous
  release current until all ten assets are ready. See [release publication](infrastructure/release-publication.md).
- **Keep all three downloads available.** Both home pages use the same release for the DMG, its checksum and the other downloads.
  Keep the current site until Trame verifies the Mac and Linux checksums and the signed Windows update.
  A Mac user agent does not identify the processor. Show the Apple Silicon requirement inside the download button.
  Keep all three links inside a native disclosure so mobile browsers and visitors without scripts can choose a package.
  Reserve `.split` for the download control. Reusing the class for the feature columns also styles their links as buttons.
  After publication, rebuild from the current master so a delayed notification cannot restore an older page.

## Mac installation

Keep the birds at sunrise in the Wren repository. The image contains the product name and installation text.
Trame supplies the Finder layout. Keep the artwork outside the signed application.

The licence worker accepts both the old receipt page and the Froment origin during the move to `/wren/`.
Browsers omit the product path from the origin.

## File Index

- [features/appearance-caches.md](features/appearance-caches.md): system colours and the browser theme across window updates.
- [features/newtab-art-cache.md](features/newtab-art-cache.md): painting inventory ownership and request invalidation.
- [infrastructure/browser-shutdown.md](infrastructure/browser-shutdown.md): profile ownership, final writes and window teardown.
- [infrastructure/loop-wake.md](infrastructure/loop-wake.md): keep the loop's wake target valid when a window closes.
- [infrastructure/poison-allocator.md](infrastructure/poison-allocator.md): delayed releases and checks with or without allocation tracking.
- [infrastructure/media-capture.md](infrastructure/media-capture.md): decoded channels and playback timing for Web Audio.
- [infrastructure/video-callbacks.md](infrastructure/video-callbacks.md): video frame callback identity, cancellation and ownership.
- [startup-profile.md](startup-profile.md): profile selection, worker ownership and startup order.
- [crash-start.md](crash-start.md): crash session ownership across concurrent browser instances.
- [http-cache-start.md](http-cache-start.md): disk readiness, cancellation and memory-only operation.
- [demo-files.md](demo-files.md): local demo links and generated pages available at startup.
- [remote-tooltip.md](remote-tooltip.md): channel path ownership for the status bar.
- [infrastructure/remote-darwin.md](infrastructure/remote-darwin.md): local channel ownership and shutdown on macOS.
- [infrastructure/remote-windows.md](infrastructure/remote-windows.md): Windows TCP admission and Winsock event ownership.
- [infrastructure/native-darwin.md](infrastructure/native-darwin.md): Apple Silicon archives and the JavaScript engine image.
- [infrastructure/macos-checks.md](infrastructure/macos-checks.md): separate checks for the GPU process, local page and installed window.
- [infrastructure/installed-window.md](infrastructure/installed-window.md): the current document and chrome establish readiness for the installed window.
- [infrastructure/macos-icon.md](infrastructure/macos-icon.md): full-size app icon from the original drawing.
- [infrastructure/directory-darwin.md](infrastructure/directory-darwin.md): directory entries and file URLs on Darwin.
- [infrastructure/idb-darwin.md](infrastructure/idb-darwin.md): positional I/O for IndexedDB files.
- [infrastructure/helper-pipe-darwin.md](infrastructure/helper-pipe-darwin.md): broken pipe handling for a helper process.
- [infrastructure/e2e-darwin.md](infrastructure/e2e-darwin.md): local page, script, font and Metal pixel checks.
- [infrastructure/e2e-windows-plan.md](infrastructure/e2e-windows-plan.md): Windows step coverage and page pixel scenario filters.
- [infrastructure/formula-runtime.md](infrastructure/formula-runtime.md): typed style values, shared defaults and completed work.
- [infrastructure/media-darwin.md](infrastructure/media-darwin.md): VideoToolbox, picture order, Metal input planes and CoreAudio output.
- [infrastructure/media-linux.md](infrastructure/media-linux.md): startup publication and selection of the Linux H.264 decoder.
- [infrastructure/media-windows.md](infrastructure/media-windows.md): Media Foundation interface receivers.
- [infrastructure/opus-channels.md](infrastructure/opus-channels.md): Opus channel mapping, output order and seek state.
- [infrastructure/page-darwin.md](infrastructure/page-darwin.md): route availability and local file truncation.
- [infrastructure/timezone-darwin.md](infrastructure/timezone-darwin.md): local time rules shared by JavaScript, history and the console.
- [infrastructure/wasm-darwin.md](infrastructure/wasm-darwin.md): Wasmtime stack limits and the Apple Silicon target.
- [infrastructure/webgl-metal.md](infrastructure/webgl-metal.md): Metal adapter selection and WebGL readback.
- [infrastructure/webgl-ipc-darwin.md](infrastructure/webgl-ipc-darwin.md): WebGL frame ownership across processes on macOS.
- [features/network-timing.md](features/network-timing.md): inspect phases without inventing time or flattening overlaps.

- [features/blocker-journal.md](features/blocker-journal.md): request ownership, pause and stable menu targets.

- [features/debug-panel.md](features/debug-panel.md): Wren's panel in the toolkit's debug window (Ctrl+Alt+Shift+D, `tk cdp debug`): the counts it shows, the switches and the acts, why it reads only what is already kept, and what was refused.
- [features/demo-states.md](features/demo-states.md): the toolkit's interface endpoint in Wren (`TRAME_DEVTOOLS`) and its demo states: the Vault unlocked, locked, asking its PIN, a licence registered, each in memory only.
- [features/fuzzing.md](features/fuzzing.md): the fuzzer of the parsers that read untrusted input (`wrentool fuzz`, `src/tools/fuzz`): why a mutation fuzzer of our own, the worker and its driver, the targets, how a finding replays.
- [features/js-cost.md](features/js-cost.md): the cost gate of the engine: the Wasm instructions of cost.js's cases and of whole Octane benchmarks, interpreted, against limits; how a run is counted, what makes the count exact, what is left out, how to change a limit.
- [features/js-engine.md](features/js-engine.md): why the JavaScript engine is the toolkit's `trame:js`, and what Wren keeps around it (Wasmtime, glue, bindings, the Wasm test262).
- [features/keys.md](features/keys.md): how Wren connects the toolkit's keymap, and the command that opens a page in a new tab.
- [features/clipboard.md](features/clipboard.md): ownership and delivery of asynchronous browser clipboard requests.
- [features/tab-drag.md](features/tab-drag.md): tab ownership, Wayland previews and drop targets.
- [features/file-drop.md](features/file-drop.md): external file offers, worker preparation and delivery to the original page.
- [features/macos-title.md](features/macos-title.md): AppKit controls with horizontal tabs and sidebars.
- [features/native-menus.md](features/native-menus.md): native menu state and command targets for each window.
- [features/detached-console.md](features/detached-console.md): event delivery, title changes and the detached console's native menu.
- [features/licence.md](features/licence.md): Wren's licence as the toolkit's Licence page and card, what Wren gives it, and the HTML card with its CSS shaders that it replaces.
- [features/network-detail-fold.md](features/network-detail-fold.md): the developer tools' Network detail beside the table as the toolkit's foldable side panel: the table's least, the share kept, the fold saved, what the rail shows.
- [features/profile.md](features/profile.md): where the profile lives, and its move to `FromentSoftware/Wren`.
- [features/settings-pages.md](features/settings-pages.md): the toolkit's standard pages in about:settings (What's new, Licence, Installation, Updates, Diagnostics), what each replaced in Wren, what stays Wren's, and why updates are Windows release builds only.
- [features/vault-helper-delivery.md](features/vault-helper-delivery.md): how wren-vault is released and signed, the pin `vault.version`, the helper in the Linux archive, its download beside a release and how a new Wren replaces it.
- [infrastructure/embed.md](infrastructure/embed.md): the Layer 7 headless browser runtime (`src/embed`: `embed.World`, `Process_Share`, canonical init and reverse teardown shared by all embedders).
- [infrastructure/frame-causes.md](infrastructure/frame-causes.md): typed `Frame_Cause` invalidation, unified errands, automatic `.Layout` follow-up on UI layout/scroll changes, and `window_at_rest`.
- [infrastructure/media-player-lifetime.md](infrastructure/media-player-lifetime.md): why closing a page never waits for a media player's threads: the player and its track stores by reference count, the callbacks cut under a lock, `players_settle` at the process's end, and what was refused.
- [infrastructure/native-cache.md](infrastructure/native-cache.md): sharing release libraries across tags.
- [infrastructure/release-publication.md](infrastructure/release-publication.md): signed source and reviewed image digest, package transfer and public release boundaries.
- [infrastructure/profile-stores.md](infrastructure/profile-stores.md): the leaf profile stores package (`src/profile`: `Store_Host`, bookmarks, closed tabs, search engines, global history) with zero `browser` or `toolkit:ui` dependency.
- [infrastructure/remote-child-processes.md](infrastructure/remote-child-processes.md): Darwin child ownership, identity, exit watches and redirection.
- [infrastructure/site-footer.md](infrastructure/site-footer.md): how both site presentations render the country flag.
