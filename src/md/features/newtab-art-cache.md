# New tab painting cache

Clear detaches the painting inventory on the loop. A worker releases the detached
entries and removes the cache files, including files with no inventory entry.
Keep one clear in progress. Do not scan or refill until the sweep finishes, and
start the sweep only after the previous scan, write or file removal finishes. A
late write must not bring a cleared file back, and a removal must not delete a
replacement.

Painting downloads use the painting cache instead of the HTTP cache. Fetch keeps
an exclusive body for these requests. It offers the allocation at completion,
after observers read their borrowed views. It retains the array capacity and
allocator for release. It never gives away a speculative or cached body. Response
filters still run in fetch. Keep their final output separate so completion does
not grow or copy the collected body.

Reserve the job before the download so a completed body always has an owner.
The blocking pool decodes it with a local codec context and a snapshot of the
decode limits. SVG rendering recurses. For SVG alone, reserve the configured
decoder stack on a thread started and joined by the blocking worker. No painting
job uses a shared decoder port.

Keep one validation outstanding. It can overlap a clear when the pool has a free
worker because validation does not write files. Stop and clear advance the
generation and reset the phase. A restarted task waits for the previous result.
Ignore stale results before they can touch the current candidate or inventory.
Release rejected input and decoded pixels on a worker. Only a current result can
start a cache write. A scan reads the cache independently of the downloader;
only a clear invalidates its inventory.
