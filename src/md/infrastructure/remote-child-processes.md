# Remote child processes

The remote client owns each child that it starts. Complete launch, stream reads, process queries and waits on a
tool thread or worker. The synchronous API gives a caller the launch error before it can advertise a session.
The browser's existing private-window command calls launch from the interface thread. Move that caller to a
worker before enabling private-window launch on Darwin.

On Unix, use Formula to launch, wait for and signal an owned child. Use the recorded signal to distinguish
termination from a normal exit with the same shell status. A timeout leaves ownership intact.
If the wait reports that the child is no longer ours, never signal it or its group.
Releasing a live child closes its streams. On Darwin, Formula also reaps it in the background.

On Darwin, session records store the start time in Unix microseconds and the exact executable path. Read both on the same
process generation. A reopened process has a kqueue exit watch and a start time. Check the generation before and
after attaching the watch so a reused PID cannot change the subject. A watch gives no authority to signal. Only
an owned, unreaped child can be signaled. Across CLI invocations, a client must use the control channel for
graceful shutdown. The current temporary-session stop path relies on forced termination, so it cannot stop a
detached session on Darwin. The current API also cannot return a signal failure to its caller.

End-to-end programs own a Unix process group or Windows job from launch to cleanup.
On Unix, Formula observes the leader with WNOWAIT. The leader stays waitable and keeps the group ID reserved.
Only the process owner can wait for the leader. No other waiter can reap it between observation and close.
Signal the group before a consuming wait, even if the leader has already exited.
Check ownership again before signaling because an earlier exit result can be cached.
A refused signal keeps both the registry entry and the waitable leader. Only a successful signal or proof
that the leader is no longer ours permits collection.
Normal cleanup waits for the leader within a separate deadline. On timeout, hand off the consuming wait
without giving the collector any pointers into the test. On Windows, the kernel owns job teardown.

The test runner keeps a process-only registry. Prepare redirections before reserving admission to spawn.
The registry lock covers publication, group signals and short exit observations. Limit each observation
so the driver can drain the streams and a fatal test can take the lock between observations.
The lock does not cover spawn, stream reads or collection. A fatal test closes admission and signals
existing trees before waiting on a condition for admitted starts. Each start publishes its tree before
releasing its admission, even during shutdown. Generic external state without a notification source
keeps its bounded probe.
The fatal path retries refused signals. In-flight starts and collection share a deadline. The fatal path
takes collection ownership only after a successful signal. A spawn that does not return within the
deadline cannot publish a handle. The system adopts uncollected Unix children when the runner exits.
On Windows, closing the job's last handle also ends its members.
Do not call cleanup callbacks from the fatal path: their data can belong to another test thread.
Print the original failure before cleanup diagnostics.
A Unix group cannot handle an external SIGKILL to its owner. A Darwin selection supervisor can
signal the test executable's group but cannot signal separate groups created inside that executable.
A test can still contact a detached browser after its control command exits. Browser and control launches
keep their individual child or observation handles.

Use the shared private socket directory for session records. A shell can change its temporary directory without
changing where another shell finds these records.

Duplicate only the requested streams into the child. With no redirection, connect all standard streams to the
null device so the child cannot hold the caller's command substitution open. With redirection, keep the caller's
standard input, as on Linux. File redirection accepts regular files only and checks the open handle
before truncating it. A FIFO cannot hold up an output open. Read the parent's pipe ends without waiting.
The launch caller selects the redirection path. It belongs to the child launch, not to the profile writer.
On Windows, pass an explicit list of inheritable handles so concurrent launches cannot retain each other's writers.
Darwin sets the pipe capacity; callers must drain large output while a child runs.
Each drain takes at most the bytes queued when it begins.
Use a bounded tail for wait-failure diagnostics. Keep the captured bytes and the final drain available
to the test.
Translate a Wren environment removal into an explicit unset for Formula. If a name occurs twice, use its last entry.

## Developer tools

On Darwin, launch build commands in an owned process group through Formula. Resolve a command path from the
tool's directory before passing a separate working directory to the child, as on Linux and Windows.
Keep the group identifier reserved until cleanup. If the leader has not exited when cleanup starts, signal
the group and give collection to Formula's detached reaper. Cleanup must not restart an unbounded wait.
Use a ten-minute default for Darwin build commands. Give the
[native Cargo build](native-darwin.md#guest-linker-and-cold-cargo-build) a 45-minute limit.
Report errors and timeouts. The shared tool does not collect usage statistics on Darwin.

Only Linux and Windows have a legacy `test_all` suite. On Darwin, the executable directs the developer to
the native unit runner and returns an error before creating reports. Do not select an empty suite to represent
an unsupported platform. Keep the scheduler's portable unit tests available. Do not substitute process
statistics or stack diagnostics from another platform. The parser fuzz driver needs a native worker build on
Darwin before it can run there.
