type: Fixed

**IndexedDB value reads**: Reading a value outside the cache no longer waits for the journal on the web loop.
Deleting a storage bucket aborts pending reads and notifies open connections in the same page.
IndexedDB rejects truncated or replaced journals and invalid value ranges during these reads.
