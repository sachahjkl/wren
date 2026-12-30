# Darwin local time

Capture the local time zone once during process startup. Call `js.timezone_prepare()` before entering the
interface loop or starting any thread that can read the zone. Standalone JavaScript tools call it before
creating a realm. Platforms that already provide the two contracts keep their current behavior.
Keep the TZif reader and its fixtures with the Darwin implementation. Other implementations use their own system providers.

Darwin normally selects an IANA zone with the `/etc/localtime` link. Read the captured link target so its
TZif rules and IANA identifier describe the same zone even if the system replaces the link. Look for an
explicit `TZ` name in the system zoneinfo directories first. An explicit POSIX rule can set the clock
without an IANA identifier. When the rules or name are unavailable,
use UTC for the missing part. The process keeps its startup zone until it restarts.

Decode the transition table and the POSIX continuation during preparation. TZif type zero applies before
the first recorded transition. The final POSIX rule applies beyond the table, including years beyond 2038.
The tables describe Unix time and do not accept leap-second TZif files. Use the same signed minute offset
for JavaScript Date, history and the console. Floor milliseconds to the containing second before lookup.
At the transition instant, use the new offset. Reject dates outside the JavaScript TimeClip range.

The startup worker publishes one immutable snapshot before any reader starts. Its IANA name and both
transition arrays belong to the process lifetime allocator. A browser session can close while another
reader still uses the snapshot. Never replace it or free it at session shutdown. The temporary file
contents and the environment string can disappear as soon as the worker returns.

The readers use a binary search or calculate a fixed number
of calendar rules. They perform no file access, system call, allocation or wait. Do not query
`localtime_r` from these readers: the runtime can take locks and check for zone changes.
