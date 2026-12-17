# Demo files

The preferences worker detects installed demos, the source checkout and generated performance pages before the first window opens.
The profile owns the resulting snapshot. The interface uses it to build about:demos without waiting for the filesystem.

The installed demos take precedence over the source checkout. Performance pages still come from the checkout when both exist.
The path and server preferences apply when the page is built. Editing them does not require another filesystem scan.

Restart Wren after generating or removing local performance pages to refresh the snapshot.
