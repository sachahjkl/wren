# Network availability and file truncation on macOS

`navigator.onLine` reads a process-wide atomic value. SystemConfiguration observes the local default path for
IPv4 and IPv6. Use the unspecified address for each family so the check never names a server, resolves a
hostname or sends a packet. A path that requires a connection is not yet available. Report offline only when
both families are known to be unavailable. An unknown result is not proof of disconnection.
Keep the flag interpretation and its tests on Darwin because they depend on SystemConfiguration.

Start the monitor once at browser startup. A serial dispatch queue owns setup and receives notifications
from the system. Resolve the initial state on that same queue so it cannot overwrite a delivered change.
Publish only the resulting boolean. No page, profile, App or loop pointer crosses this boundary. The system
wakes the dispatch queue when a path changes. The getter has no frame to invalidate or event to deliver.
Keep the monitor for the process so closing a window never waits for it.

The store uses `std:os.truncate` on its already open file. It does not resolve a path again. A failed
truncation leaves the cursor, accounted size and origin quota unchanged. Keep the existing worker routing
and origin isolation, including the temporary file for an uncommitted writable.
