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
Trame writes the clean end on its own worker. The shutdown watchdog can still close the session before it ends the process.
