# Profile startup

Before creating a window, the browser resolves the profile folder on a worker.
On macOS this worker also reads the process time zone before the first history or JavaScript task can use it.
The standalone JavaScript tool prepares the same snapshot and records its stack bounds before entering Wasmtime.
The log belongs to the regular profile. A private window copies only its initial settings to a separate folder.
If the private folder cannot be created, startup fails instead of opening the regular profile.
The browser installs the crash handler on its own thread, then a worker loads the user and administrator files.
Preference registration still applies the order defaults, user file, command line, then policy.

The recovery worker starts after the single-instance decision.
It reads the previous run's recovery state and writes the new marker before a window or a restored page can start.
The marker stores the PID and the process creation time in 100 ns units since 1601.
On macOS, the worker gets the start time from the remote process identity API and converts its Unix microseconds.
A matching start time identifies the live owner even when the OS can reuse its PID.
It also opens the saved view layout directly in the app's Views.
The queued store keeps a pointer to itself, so startup must keep the Views at that address.
The loop registers and attaches the views after startup.
Rollback closes the store if a later stage fails.

Load the saved service worker registrations before restoring the first tab. The restart scenario seeds
a registration and a session for an unused loopback address. Only the saved worker can supply the document.
Check the first navigation after a cold start and again after a normal shutdown, with shipped JavaScript code.

`host.thread_call` gives a worker exclusive use of its input and result until it joins.
Use it before the UI loop starts or after it stops, including for private folder cleanup.
If the thread cannot start, fail startup without reading a partial profile or bypassing the worker.

The profile startup worker starts the toolkit chores before the first State can submit work.
It also prepares the optional interface endpoint before the initial window submits it.
Preparation does not listen for connections. The submitted start resolves the environment and opens the listener on the chores.

On macOS, native window startup primes Trame's system appearance cache before Wren derives page settings.
Wren uses that cached dark-mode preference. Trame updates its cache and serial during the native event pump.
After a complete window pass, Wren compares the cached serial and applies any change to the page settings.
Minimized windows keep their redraw request until they become visible.

## Instance ownership

Setup passes the app to each status and quit request. Resolve the name from that app's profile for each request.
An empty or unresolved profile path, a missing executable identity or an unacknowledged request returns false.
The installer commands run before the window loop. On macOS, the query worker resolves both paths and sends the request.

On macOS, Linux and Windows, a startup worker claims the instance name or forwards the launch to its owner.
A refused or unresponsive owner stops startup. A different executable keeps the separate-window behavior.
Attempt the handover once. A launch that arrives before admission opens or while it is closing must be started again explicitly.
Prepare file addresses before contacting the owner so invalid paths cannot produce a partial handover.
An ordinary argument that names an existing file must resolve before it can join that handover.
The startup worker keeps the raw claim until the browser can open pages and wake its loop.
Rollback tells that worker to release the claim. Starting the listener transfers the claim to Trame, even on failure.
The worker keeps a duplicate of the profile lock until the listener succeeds or rollback finishes.
This keeps a new owner out while failed startup still has queued profile writes.
Publish the listener only after the other fallible startup steps. After publication, every accepted launch belongs to the browser.

The listener acknowledges a launch only after validating and copying the complete packet into its bounded FIFO queue.
Malformed packets, failed copies, and packets received when the queue is full or admission closes are refused.
One listener publishes queue slots and one loop consumes them. A slot remains occupied until its last address opens.
The listener reclaims a released slot before it reuses it. The loop never frees the packet.
The queue bounds both pending memory and the maximum work needed before the final save.
Only the loop opens tabs, raises the window, opens Setup or handles Quit.
The loop opens one address per turn and keeps the first tab selected unless the user changes it.
It checks pending work outside individual window frames so minimizing a window or pumping native events does not strand a launch.
AppKit wakes through NSApplication. Other window wakes borrow the current native target.
Publish a replacement before retiring a target, then let an in-flight wake finish before destroying the old window.

Closing stops admission but keeps the profile lock. Wait outside the event loop until the last handler has published its work.
Apply every remaining launch before capturing the final session. Do not raise a closing window.
The shutdown test waits for the transport acknowledgement, then stops the loop before another launch turn.
Read the saved session from disk to check that the acknowledged address is present exactly once.
Keep the profile lock until teardown finishes the queued profile writes.
Wait for Trame's stop completion before freeing the launch queue or starting a replacement process.
