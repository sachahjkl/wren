# IndexedDB positional files on macOS

The Unix journal and checkpoint use the value handle from `std:os`. The zero value is closed. Clear the
owning copy after close. The storage worker keeps the original descriptor across replace and unlink.
An operation on that handle never opens the current path or moves the file position.

Reject negative offsets and transfers whose end exceeds the signed file size range. Read until the
requested range is complete or an error or EOF occurs. The library retries interrupted operations and
short writes. A write succeeds only if the library reports the complete range without error. Truncate
the open file to repair a partial write or extend it without reopening its path.

Use the standard library to rename over a checked destination or publish to a vacant name without replacement.
Sync the parent directory after either rename succeeds. A sync failure cannot undo the rename.
Unlink removes the name in one operation
and leaves the old file accessible until its last descriptor closes. The persistent format, transaction
protocol and storage scheduling do not depend on these OS calls.

Windows uses native write-through moves for both kinds of rename. It retains explicit offset I/O. The pinned Windows
`std:os` positional calls save and restore the file position, which is unsafe for concurrent access
to one handle.

## Journal appends

The manager submits every persistent batch to its storage worker. This includes the first open
and small relaxed appends. The worker borrows the current generation's handle or opens the
journal from an owned path. Keep one batch in flight per origin.
Create the first journal exclusively. If a file appeared after the empty load, fail the commit.
An interrupted header selected at load keeps its checked handle and can still be rewritten.
Use exclusive creation for a new journal or a temporary journal or checkpoint file. In a running browser,
the IndexedDB storage worker publishes these files. The profile writer does not own the generation or its handle.

## Journal selection

The profile keeps generation zero at `idb/<stem>.widb` and later generations at
`idb/<stem>~N.widb`. The loader checks file types without following links.
Try regular journals in descending generation order. Skip journals whose headers identify a foreign
file. If a journal uses an unsupported IndexedDB version, keep the origin in memory.
If a journal cannot be opened or read, leave the origin closed so a retry can recover its
latest commits. Writing to an older generation in this case can split the journal history.
If there is no valid journal, an empty regular file or an exact prefix of the current header
can recover an interrupted creation. The prefix includes any version bytes that reached disk.
Generation zero can contain only the header. Compaction always writes a schema batch, even for an
empty origin. Without a usable checkpoint, a compacted generation needs at least that complete batch
before replay can repair a torn tail. Keep both generations if replay cannot validate the first batch.
A read error or a malformed operation in a batch with a valid checksum fails replay.

Compaction writes the schema and live records as separate batches. The journal format has no
snapshot end marker. The copy worker records the exact snapshot length before it hands off.
The tail worker requires that length and a valid regular journal before it appends.
The copy and tail workers read the retained source handle. If the source name no longer identifies that handle,
they leave the published generation unchanged.
If the checkpoint directory is readable, its journal length also detects loss of complete batches.
It publishes the checkpoint first so a failed checkpoint publication leaves the old journal
current. An orphan checkpoint in the current format can be replaced when a later compaction
tries the same unused journal generation.

If a store section fails to load, discard the section and replay the journal from its header.
Only make the store resident after replay reaches the requested end without a read or decode error.
Open existing files without following the last path component. Check the type on the open handle.
Reject multiple hard links on a write handle. A write through one name can change another origin's file.
Check the current format before reading a journal or using bytes from an earlier checkpoint.
Check the source checkpoint's journal length before using saved section offsets.

Clean up older IndexedDB generations only after the selected journal has passed validation and replay.
Keep foreign files, non-regular entries and unverified generations. An occupied destination can
block compaction, so the worker must check it before publishing a replacement.
Apply the same checks to ordinary checkpoints. Write a temporary file only if exclusive creation succeeds
or its open handle has the current header or an interrupted prefix. Publish to a vacant name without replacement.
Replace an existing checkpoint only if it has the current header.
Before renaming or unlinking, compare the entry with the checked handle. The filesystem calls cannot make
that comparison atomic with a name-based replacement or unlink. External changes to the profile directory
in that interval, or changes to file contents through another handle, are outside this guarantee.
Close the old checkpoint handle before replacement so it does not block the rename on Windows.
Names and headers do not authenticate files. The exact encoded origin stem and the complete generation
suffix assign a name to an origin. The current header identifies its format.
The inventory counts only canonical names with complete current or unsupported headers on regular files.
It skips entries that disappear during the scan. A noncanonical escape cannot be listed under a different origin.
All filesystem checks stay on the storage worker.

## Write completion

Adopt a new handle before resolving transactions or publishing their value offsets. A relaxed
batch completes after the write. A strict batch also needs a successful file sync. On an open,
write or sync error, finish the affected transactions with an I/O failure.

The pool invokes the discard callback if it cannot publish a batch or stops before taking it.
Discard resolves the in-flight and queued commits with an I/O failure. It does not open, write or
truncate the journal. Keep the last published length and handle so a later commit can retry.
Closing a client detaches it from the in-flight transactions. The batch still resolves for the
other clients and releases its references.

Mark the origin as clearing before aborting transactions. Suppress undo for any commit that
outlives the clear, including the system transaction for `deleteDatabase`. Wait for every job
that can read or change the journal, including compaction, before deleting its files.
For a site clear, a worker admits a bounded group of origins to the manager. A refusal can
complete inside admission. Keep a reference for the worker until it has submitted the entire
group. Only the last release posts the result to the loop. This keeps callbacks independent
of the issuing thread and prevents an immediate refusal from freeing the worker's input.
The clear requester receives the result after the file operation and before Wren refreshes the
inventory. A bucket deletion promise waits for the same result. If deletion fails, keep the
origin closed to new requests until a retry succeeds. Read directory names without requiring
metadata for unrelated files. Match complete generation and temporary-file suffixes.
Remove current journals and checkpoints, including recoverable creation prefixes, during explicit clear.
Skip unrelated files and non-regular entries. Report failure if a required deletion fails, a candidate
cannot be checked, or a candidate has a WIDB or WIDX version that this build does not support.
Some deletions can have finished before a failure. A retry checks the remaining names.

A refused read releases its job and fails the requests that need it. A later request can retry.
An aborted upgrade reports AbortError to the open request. The transaction retains its own error.
If the pool refuses the compaction tail, keep the old generation and release the write hold.
The next load can remove the uncommitted temporary files.

Journal parity slots belong to value readers. After remap, retire the old handle only after the
last job that can borrow it completes. Transfer the handle to the cleanup worker.
If cleanup is refused, the origin retains the detached handle without reopening or deleting a name.
The next tail worker closes it before the parity slot is reused. Clear, idle unload, and final
destruction also take responsibility for detached handles.

If clear is waiting when the tail publishes, keep the new handle detached for the clear worker.
Clear waits for the remaining borrowers, then takes the live and detached handles.
A refused clear returns ownership to the origin and leaves the files alone.
Once a clear runs, it closes all transferred handles even if deletion fails.
An idle unload that has started keeps the origin reserved until the close result arrives.
A refused unload returns ownership. A reopen waits for the admitted unload to finish.
The load worker reads resident values before it removes older generations. If the read fails,
the worker closes the candidate handle and keeps both generations.

Close the last clients, then drain the storage worker and the loop completions. Give the worker
exclusive access to the journals for final sync and close. If a persistent profile has a loop but no
shared pool, its page storage manager owns a single worker. Both pools use the same value cache limit.
Only offline callers and tests without a loop run storage work inline.

## Journal value reads

Select records under the manager lock. Build one reply chunk with the cached bytes and the ranges
that still need reading. Give the worker its own reply buffer and generation paths.
Open each required generation once per attempt. Check on that handle that the journal is regular,
has one link and the current header, and still identifies the generation retained by the origin.
Require at least the published length recorded when the job was submitted. Validate each range
against the open file and reply buffer before reading. Fill the ranges without the manager lock.
Compaction can publish a new generation during a read. It waits for the read jobs before retiring
the old journal. If a read fails and compaction has remapped its record, refresh the remaining
offsets in the same transaction. A refused job does not retry. Clear and shutdown wait for the
read jobs before removing the origin. An unhandled read error completes the request with an I/O error.

Keep the transaction's scope and its current request until the reply arrives. A later request
cannot execute in that transaction while a read is outstanding. An abort drops the reply and
settles the current request with the rest of the queue. The guest completes the request in its event
task. A list request or index build consumes one reply chunk at a time without repeating completed
chunks. A completed read can add a small value to the normal cache. The reply never pins a cached value.

Reserve a client queue slot before accepting a read. READ acknowledges admission without allocating
a reply in the guest. The completion borrows the
bytes from its owned guest reply until the handler returns. Keep the read's transaction identifier
outside the reply so a failure to allocate or decode the reply can still fail the request.
If index population cannot start or finish after the schema change, abort the upgrade and restore
the previous schema. An aborted transaction cannot become active when a delayed reply arrives.

Deleting a bucket clears its IndexedDB origin. Keep the live realm's client for that name so
it can deliver transaction aborts and connection closures. A recreated bucket uses the same
client in that realm. Its new connections and transactions have new identifiers. A realm
that closes drops its clients and their queued events. A pending clear looks up its requester
by client identifier, so its completion cannot reach a replacement realm.

The cold-profile guest test owns an ephemeral loopback HTTP listener so it can run without the Go test server.
