type: Changed

**Atomic unique download names.** Duplicate downloads now reserve the next free numbered name (`name (2).ext`, `name (3).ext`) atomically so concurrent downloads never overwrite each other.
