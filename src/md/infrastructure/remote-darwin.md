# Local remote control on macOS

The existing Wren channel keeps its line protocol over a Unix stream socket. A short path under the
system's sticky temporary directory fits every valid channel name in Darwin's socket address.
Use lowercase digest names to keep case-distinct channels separate on case-insensitive volumes.
Validate the directory without following links. Both ends verify the peer's effective user ID.

Serialize changes to socket names through a nonblocking lock on the directory. Keep an exclusive
per-name lock for the lifetime of the listener. Record the socket's file identity in that lock.
A restart or stale cleanup can remove only that recorded socket after acquiring the per-name lock.
A full listen queue does not prove that the owner died. If a crash leaves no complete identity,
leave the socket alone. At shutdown, remove only the entry created by this listener.

Open the listener during startup and close it during teardown, outside the interface event loop.
The listener and client threads use nonblocking sockets. Limit each poll so the workers can observe stop
requests even when an idle client never sends or a client never reads. A pair of bounded single-producer
queues transfers lines for each client without a transport lock on the browser loop. A full inbox pauses
the reader. A full outbox ends the connection after the replies already queued. The listener thread
reclaims retired clients so the browser loop does not join them.
If client registration fails, release the admission gate and join the worker through `threads.destroy`
before freeing the connection. The worker exits without using the socket, which the accept thread still owns.

An idle listener polls at the same bounded interval to reclaim retired clients and resume queued requests.
The loop processes a fixed number of deliveries per turn. The listener requests another turn when needed.
The tests use private temporary directories and do not resolve a real remote channel.

## Developer TCP transport

The existing developer opt-in starts a separate listener on IPv4 loopback. Keep the byte stream independent of the
named channel and leave HTTP, WebSocket and handshake checks with the adapter. Use Formula's TCP socket library
to prepare the descriptors and suppress SIGPIPE. Start and stop outside the interface event loop.

The adapter marks a connection as closing before it asks the transport to close it. The transport can still
deliver queued input while it flushes the close frame or refusal. Ignore this input and any late command reply.
When an upgraded connection closes, detach its Wren operations and event subscription from the supplied App.
Frame tests without an App can check protocol closure without touching thread-local browser state.

One worker owns the listener and every client socket. Nonblocking I/O and a bounded poll let it serve other peers
and stop even when a client stops reading. Use the named channel's single-producer queue pattern for the two
directions. A full inbox pauses reads. A full outbox refuses further replies and closes after the accepted replies.
The worker publishes closed slots after its last read. The loop drains the inbox before retiring the slot and
notifying the adapter. Only then can the worker reclaim and reuse the slot.

Bound deliveries per loop turn. Tag posted work with the listener generation and keep client identifiers across
restarts. An old callback cannot inspect the next run's queues, and a delayed reply cannot address a new client.
Tests exchange synthetic bytes with an ephemeral loopback listener. Linux exercises the same worker through the
test fixture and keeps its existing production transport.

An offscreen window has no window server to acknowledge a state change. Let Trame apply the state and its
rectangle together on every platform. Keep the saved normal rectangle when switching between maximized and
fullscreen. Apply explicit bounds last, then resize the render target if the final size changed. On Apple
Silicon the offscreen target uses the same Metal device as a visible window. Metal has no software adapter.

## End-to-end child failures

Redirect the launched browser's default stderr to a private per-launch directory under `build/e2e/children`.
Keep caller-specified stderr and merged output as requested. Store only stderr and the child's PID and observed exit code.
Record the PID at launch so a trap in the test runner can leave evidence even when its cleanups cannot run.
On a fatal remote error, give the browser a short, bounded wait to publish its exit status before the runner exits.
Use `-1` when the remote process API has no exit code. A missing exit-code file means the runner did not record one.
Keep the directory on scenario failure and remove it on success. Never copy a profile or read any browser log file.
