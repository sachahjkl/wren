type: Fixed

**IndexedDB saves and clears site data in order.** A storage worker writes the journal, even without a shared worker pool.
Wren finishes queued commits before closing the journal and reports a clear only after it removes the journal.
If an upgrade transaction aborts, its open request reports `AbortError`.
