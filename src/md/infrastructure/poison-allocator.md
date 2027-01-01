# Poison allocator

Use the same diagnostics queue with and without leak tracking. An arena chunk can be
allocated or retired during a frame. It must not enter the quarantine lock, scan an
eviction, or return storage to the backing heap from that callback. The diagnostics
consumer admits releases to quarantine and owns eviction. Native heap hooks retain
their separate path for releases outside Wren's allocator.

Claim a live address before reading or poisoning it. A failed resize restores the claim
and leaves the old bytes intact. A successful resize copies only live bytes and poisons
the old block before returning. A resize to zero retires the allocation without a
replacement. Keep the aligned user address as the identity of the allocation. If it
differs from the backing address, release the backing address after quarantine.

Leak accounting uses the allocation identity and requested size. Arena chunks use the
same ownership and poison checks without appearing as live user blocks. The consumer
must stop after producers because the queue also owns releases in poison-only builds.
Drain any final records from destroying the consumer thread. Scan the quarantine at
poison-only shutdown because this mode does not produce a leak report.

A failed release must stop the producer before it can return a guarded block to a caller.
Publish the address and the cause, then trap. Only the crash handler formats that record.
The handler never follows the address. It reports no size because the block can already be inaccessible.
Writing to standard error in a failure branch marks the whole callback as blocking.
That breaks even a successful allocation in a nonblocking frame.
The Windows double-free test reads the allocator message from the crash report's log section.
Require a complete exception report with the faulting stack and a nonzero allocation address.
The freed-write test still reads the quarantine scan diagnostic from standard error.

On Darwin the producer calls the backing allocator with its current context.
The allocator argument selects the untracked heap. The current context preserves the frame's callback checks.
Only the consumer can release a quarantined block and report a rejected release to standard error.

The queue removes the allocator's quarantine wait. It does not reserve storage for
arbitrary frame requests. Native backing heaps can refill through the system, and Windows
guard pages still commit and decommit synchronously to detect stale reads immediately.
Frame-owned data that needs a system-call-free allocation path needs storage prepared
before the frame.
