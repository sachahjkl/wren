# Windows developer TCP admission

The developer opt-in starts a listener on IPv4 loopback. The accept thread owns the listener.
Each client worker owns its read and close events. Clear the Winsock event record and reset its
event together before draining the socket. Resetting the event alone leaves the old record pending.

When the worker count reaches the admission limit, the accept thread checks each peer with a
nonblocking peek. An idle socket still counts. EOF or a socket error frees capacity before its
worker exits. A peer with unread bytes still counts until those bytes are drained. The accept thread
does not wait for a close that Winsock has not reported yet. The registered client count describes
the list that the loop still owns, which can include clients pending retirement.

The test holds every initial worker behind a gate. It checks refusal at capacity, then waits for
Winsock to signal the initial peers' closes without releasing those workers. Closing the client
handles alone gives no ordering between those closes and the replacement TCP connection.
