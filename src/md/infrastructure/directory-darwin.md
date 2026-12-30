# Local directory listings on macOS

Read the folder as a stream. The listing keeps the first visible names that the file system returns, then
sorts those rows with the existing natural order. Count the rest without reading their metadata. Dot names
count as hidden when the preference is off. Keep the name bytes from the stream so an escaped link opens
the same spelling, including decomposed UTF-8 names.

Resolve each kept name against the open directory descriptor. A symbolic link keeps its name and link
marker. Use the target size, date and kind when it resolves. Otherwise use the link's own metadata.
If an entry disappears after enumeration, keep its observed name with empty metadata. The counts
describe the names that the stream returned. A stream error fails the listing.

Use Formula's Linux directory records and Darwin's libSystem directory bindings. Classify open and stat
errors with the target's POSIX error names. Keep the worker path and the HTML renderer as they are.

## Local paths as file URLs

Fetch uses the host path rules for every caller, including Finder and CLI document launches.
On macOS and Linux, multiple leading slashes identify the local root. Encode a drive-like first
segment so the URL parser keeps it as a literal name. Keep other colons and escape filename bytes
without trimming or normalizing the name. On Windows, keep drive and UNC paths.

Reserve the URL buffer before writing. If the reservation fails, return no URL. The CLI reports
the failure and Finder clears the current batch without opening a tab for the failed path.

## Installed demo pages

The preferences worker resolves the running executable through symbolic links. For an app bundle,
prefer `Contents/Resources/demos` when it contains a regular `index.html`. This lets offline links
use bundle files even when a checkout is nearby. If the bundle has no index, check the folder
beside the executable and then the checkout. Server-only links still use the test server.

## CLI document launches

Trame removes one valid leading LaunchServices process serial number from the arguments after the executable.
On macOS, the first `--` ends browser option parsing. The remaining arguments are literal filenames, in order.
The first word before `--` can still select `ctl`. Give the control client its original arguments, including its own separator.

The preferences worker converts ordinary addresses and literal filenames before the single-instance decision.
Resolve relative literal filenames against the working directory without checking whether they exist.
Keep the filename bytes when encoding the file URL. A filename like `--help` or `notes:12` must open as a file.
If a filename cannot be resolved, report the error and stop startup.
The startup call owns the prepared addresses. Forwarding, crash recovery and initial tabs use that same list.
