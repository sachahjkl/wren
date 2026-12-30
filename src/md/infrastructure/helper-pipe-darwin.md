# Vault helper input pipe

The Vault writer protects its own pipe before the reader starts the helper. Linux writes raise
`SIGPIPE` on the calling thread. Block that signal for the life of the writer, so any pending
signal ends with the thread.

Darwin's [pipe write path](https://github.com/apple-oss-distributions/xnu/blob/xnu-8792.61.2/bsd/kern/sys_generic.c)
can signal the process. A thread mask cannot protect other threads from this signal. The writer sets
[`F_SETNOSIGPIPE`](https://github.com/apple-oss-distributions/xnu/blob/xnu-8792.61.2/bsd/sys/fcntl.h) from `std:sys/darwin`
on its private write end. The helper inherits only the read end, which has a separate open file
description. Neither path changes the process signal disposition. Windows needs no protection.

The reader creates the pipes and gives the write end to the writer. It waits for the protection
result before starting the helper. If protection fails, the writer closes its end without writing.
The reader closes its ends and reports a failed start. The writer clears queued frames off the
interface thread.

Once a write fails, the writer closes the input and stops taking frames. The reader still owns
the child and reports its exit.
