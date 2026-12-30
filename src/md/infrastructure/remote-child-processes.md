# Remote child processes

The remote client owns each child that it starts. Complete launch, stream reads, process queries and waits on a
tool thread or worker. The synchronous API gives a caller the launch error before it can advertise a session.
The browser's existing private-window command calls launch from the interface thread. Move that caller to a
worker before enabling private-window launch on Darwin.

On Darwin, use Formula's child launch, pipe setup and detached reaper. An owned child keeps its PID until its
parent collects its status. Distinguish an ordinary exit code from a terminating signal. A timeout does not
give up ownership. Releasing a live child closes its streams and gives collection to the detached reaper.

Session records store the start time in Unix microseconds and the exact executable path. Read both on the same
process generation. A reopened process has a kqueue exit watch and a start time. Check the generation before and
after attaching the watch so a reused PID cannot change the subject. A watch gives no authority to signal. Only
an owned, unreaped child can be signaled. Across CLI invocations, a client must use the control channel for
graceful shutdown. The current temporary-session stop path relies on forced termination, so it cannot stop a
detached session on Darwin. The current API also cannot return a signal failure to its caller.

Use the shared private socket directory for session records. A shell can change its temporary directory without
changing where another shell finds these records.

Duplicate only the requested streams into the child. With no redirection, connect all standard streams to the
null device so the child cannot hold the caller's command substitution open. With redirection, keep the caller's
standard input, as on Linux. Read the parent's pipe ends without waiting. Darwin sets the pipe capacity; callers
must drain large output while a child runs. Each read takes at most the bytes queued when it begins.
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
