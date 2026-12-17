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

`host.thread_call` gives a worker exclusive use of its input and result until it joins.
Use it before the UI loop starts or after it stops, including for private folder cleanup.
If the thread cannot start, fail startup without reading a partial profile or bypassing the worker.
