type: Fixed

**Linux event-loop and worker wakeups.** Use `FUTEX_WAIT_PRIVATE` in timed semaphore waits across the event loop, page thread, image pool, thread pool, JS workers, and shutdown so Linux threads wake immediately on `sync.sema_post` instead of sleeping until timeout.
