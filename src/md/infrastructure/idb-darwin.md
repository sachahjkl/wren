# IndexedDB positional files on macOS

The Unix journal and checkpoint use the value handle from `std:os`. The zero value is closed. Clear the
owning copy after close. The storage worker keeps the original descriptor across replace and unlink.
An operation on that handle never opens the current path or moves the file position.

Reject negative offsets and transfers whose end exceeds the signed file size range. Read until the
requested range is complete or an error or EOF occurs. The library retries interrupted operations and
short writes. A write succeeds only if the library reports the complete range without error. Truncate
the open file to repair a partial write or extend it without reopening its path.

Rename the temporary file over the destination in one operation. Keep the directory sync after a
successful rename: a sync failure cannot undo the replacement. Unlink removes the name in one operation
and leaves the old file accessible until its last descriptor closes. The persistent format, transaction
protocol and storage scheduling do not depend on these OS calls.

Windows retains its explicit offset I/O and write-through replacement. The pinned Windows
`std:os` positional calls save and restore the file position, which is unsafe for concurrent access
to one handle.
