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

The queue removes the allocator's quarantine wait. It does not reserve storage for
arbitrary frame requests. Native backing heaps can refill through the system, and Windows
guard pages still commit and decommit synchronously to detect stale reads immediately.
Frame-owned data that needs a system-call-free allocation path needs storage prepared
before the frame.
