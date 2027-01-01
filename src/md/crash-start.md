# Crash session startup

Only the standalone entry point claims process diagnostics. It opens its crash session before it starts the Wasm runtime.
The crash worker finds stale markers, writes this process's marker, then finds the newest report.
The standalone App takes the report path before it enters the interface loop.
The recovery bar can then open the report on its first frame.

An embedded process can run several Apps with separate profiles. These Apps keep the caller's logger context.
They do not install a process logger, set a fatal report source or read and write the standalone crash session.
Do not mix these entry modes in one process. Refuse a mixed start before creating an App or touching its profile.
Clearing a caller's context is not enough: a worker can take a new context from the process logger.

Run each ownership test in a separate process because the crash claim lasts until exit.
Pass only the test name and profile root as environment overrides. Windows per-drive entries belong to the inherited environment.
Capture both output streams in a file so the parent can enforce the deadline without waiting for a pipe.

Join the worker during startup, while the result storage is still valid.
If the worker cannot start, fail setup before opening a session.
Keep the crash handler installed on the starting thread: its stack setup belongs to that thread.

The fatal handler reads a fixed log tail that lives until process exit. Only the accepted crash installation
can attach its open log to that tail and publish its logger to process contexts.
If the log cannot open, the standalone App still owns the crash session and the tail stays empty.
Private starts keep crash diagnostics in the temporary profile. They do not open a file log in the original profile.
The log can close and free its writer while the fatal handler still reads the last complete lines.

Trame can grant session ownership on a platform that keeps its own fatal handler. Only an App with a Trame
handler can publish its preference text. Other profiles can save their own
files but cannot change this source. The profile loading worker exports the user layer before starting the saver.
The saver publishes the exact bytes only after a successful write. A failed export or save leaves the last text
in place. Trame's bounded snapshot outlives the App and gives the handler a complete copy or no settings text.

On failed runtime setup or normal last-App teardown, close the session before the process share becomes available.
Trame writes the clean end on its own worker. The watchdog starts before the final profile save.
If the deadline expires while the session is open, leave its marker for the next start.

The first active teardown sets the watchdog deadlines. The last active teardown retires its watchdog.
A new teardown can start while the previous report worker finishes. Each worker keeps its own state.
The deadline thread does not inspect teardown or thread state, write reports, or join workers.
It gives the report worker a bounded chance to write diagnostics and, on Windows, collect stacks.
Then it ends the process with status 124, even if a diagnostic blocks.
On Windows, the deadline uses the native termination entry point. Trame's ordinary exit hook writes
an exit report and removes the session marker. That hook can wait for the same locks as the stuck
teardown. Keep it out of the deadline path so the next start can recover the session.
If Wren cannot allocate the watchdog or start its deadline thread, it exits with status 1.
If only the report worker cannot start, the deadline still applies.
