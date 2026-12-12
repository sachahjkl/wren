# Blocker journal

The loader owns the pending ring. Hand its storage to one job at a time instead of copying the log
or lending mutable slots to a worker. Sequence numbers survive clearing. The eviction boundary survives
capacity changes, including a shrink and a grow between jobs.

The worker merges pending requests into its history. Pause leaves new requests in the pending ring.
Filters still apply to the frozen history. A filter generation rejects stale results, but new arrivals
alone never cancel a publication: a busy page must not starve the reader.

Trame owns selection and the URL copy buffer in display order. Wren owns the extra cells in that same order.
The menu identifies a request by sequence, never by its position in either ring. A missing target must
not redirect an action to another request.

The job owns both rings until delivery. Closing the dashboard detaches the job without draining unrelated work.
The pool discards queued jobs. After the workers stop, discard their undelivered results from the loop too.
Only the dashboard that still holds the job can take its history and cells. A late callback releases everything else.
