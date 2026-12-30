# Crash session startup

The first App opens the process crash session before it starts the Wasm runtime.
The crash worker finds stale markers, writes this process's marker, then finds the newest report.
The first App takes the report path before it enters the interface loop.
The recovery bar can then open the report on its first frame.

The process share stays busy until startup finishes, so a concurrent App cannot open another crash session.
Join the worker during startup, while the result storage is still valid.
If the worker cannot start, fail setup before opening a session.
Keep the crash handler installed on the starting thread: its stack setup belongs to that thread.
Concurrent Apps wait for that installation to finish before they can open a crash session.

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
