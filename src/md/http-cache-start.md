# HTTP cache startup

The loop publishes the cache before the disk index is ready. This lets requests wait on cancellable tickets and lets
about:cache show that the index is loading. A cache without a disk is ready at once.

The disk writer owns the directory path. It creates the directory before it reads the index. The loop applies the result
before it resumes the requests. If the directory is unavailable, the cache becomes ready in memory.

A clear requested during startup queues behind the index read. The loop discards that index so the clear cannot leave
old entries visible. Closing the cache invalidates its posted results and drops its tickets. It joins the workers after
the writer finishes its queue. Closing before the index is ready does not save an incomplete snapshot.
