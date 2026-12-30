# Plan Windows page pixel scenarios

The Windows table gives the scenario runner an explicit name filter. Schedule the CSS effects check and each
portable video check in separate steps so a failed capture identifies the scenario.

The source scan collects `@(test)` declarations from both branches of a compile-time condition. Keep the
Darwin H.264 procedure in the Darwin runner registration only. The Windows table can then use the same
source scan for the video file as for other scenario files. All video runner entries still require selection
by name.

Check file coverage and the generated pixel scenario filters against the Windows table without starting a browser.
Run these checks on Linux too so a plan regression does not need a Windows desktop to reproduce.

## Reopen MediaSource after playback ends

Register the scenario once in the portable runner. Use the same WebM Opus packets on Linux, macOS and Windows.
Windows decodes Opus through Media Foundation. The scenario needs no video decoder or test server.
Schedule it as a web subject in the Windows `other` group. Run the web harness leak check after the scenario
in the same process. Check the Windows filter on Linux, including the final leak check.

## Web scenario failure reporting

Failure lines from the web test harness use temporary storage. The harness writes each line synchronously.
The section owns only the recorded message until it reports or discards it.
