# Profile startup

Before creating a window, the browser resolves the profile folder on a worker.
The log belongs to the regular profile. A private window copies only its initial settings to a separate folder.
If the private folder cannot be created, startup fails instead of opening the regular profile.
The browser installs the crash handler on its own thread, then a worker loads the user and administrator files.
Preference registration still applies the order defaults, user file, command line, then policy.

The recovery worker starts after the single-instance decision.
It reads the previous run's recovery state and writes the new marker before a window or a restored page can start.
It also opens the saved view layout directly in the app's Views.
The queued store keeps a pointer to itself, so startup must keep the Views at that address.
The loop registers and attaches the views after startup.
Rollback closes the store if a later stage fails.

On Linux, Wren starts Trame's instance server when the browser is ready for its first loop turn.
The server answers status requests while the browser waits for window events.
It posts quit to the loop and publishes owned copies of launch messages in a queue.
Only the loop changes the browser state. The server uses its own scratch arena.

The server gets a duplicate of the profile lock descriptor. Closing its socket and joining its thread stops
new handovers before Wren drains the accepted launches into the final session.
Wren holds the original lock descriptor until the profile writes finish.
Windows keeps its message window on the browser thread.

`host.thread_call` gives a worker exclusive use of its input and result until it joins.
Use it before the UI loop starts or after it stops, including for private folder cleanup.
If the thread cannot start, fail startup without reading a partial profile or bypassing the worker.
