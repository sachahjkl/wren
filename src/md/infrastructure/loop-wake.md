# Browser loop wake ownership

The loop can wake from a worker after it posts work. A worker can stop between reading the wake target and signalling it. The interface must still close that window and route later wakes to the next window.

Each browser window owns a retained Trame wake target. Publish that target while the loop uses the window. Replace it before destroying the window. Retired targets keep their Trame references until no sender can still use them.

A sender increments the reader count before loading the published target. Sequential consistency orders both operations against publication and the check for readers. A sender that can read an old target must be counted before the interface can reclaim it. Acquiring a reference after an unprotected load leaves a gap for reclamation.

The interface collects retired targets between frames when no sender is borrowing. It never waits for a sender.
Cap the idle wait while a retired wake target remains. An old sender can signal only the old window, then return
its borrow without waking the new window. At final shutdown, clear the route and collect after the loop's producers stop.
The Linux signal handler takes the same borrow and only uses atomics and Trame's eventfd write.

An in-flight post can signal the old target after the route changes. Its work is already in the loop, so the next pass sees the pending wake before it waits.

The preference saver cannot keep one native wake target: the front window can change, and Linux and offscreen waits
use a target of that window. Bind the saver to the App instead. Publish a pending flag before borrowing the route.
Before sleeping, publish the target of the window being waited on, then check the flag. Sequential consistency orders
these operations. If a sender read the old target, the interface sees pending work before it can sleep on the new one.
Clear the flag before retrying publication and checking errors. Keep the existing timer if the wake cannot be delivered.
The saver never reads a window or changes another producer's deadline. Join it before freeing the App or collecting
its final retired wake targets.

On Linux, real windows on one thread share an eventfd. Each offscreen window has its own eventfd.
The fixture identifies each descriptor by its reaction to a wake. The retained target is opaque.
After close, a fresh wake reaches only the successor. A sender that resumes after deactivation wakes neither window.
The retired descriptor stays open until the last sender returns its borrow and the interface collects the target.
