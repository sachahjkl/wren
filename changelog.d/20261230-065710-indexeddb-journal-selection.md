type: Fixed

**IndexedDB journal recovery:** Wren skips directories, links and foreign files when it opens a journal.
Wren keeps the previous journal if the first batch of its replacement is damaged or compaction cannot finish.
If a store loses its checkpoint section, Wren loads it only after replay of the required journal range succeeds.
Wren preserves unrelated files during compaction, checkpoint publication and site-data removal.
If another file takes the first journal's name before the first commit, the commit fails.
