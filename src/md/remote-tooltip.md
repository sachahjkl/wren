# Remote control tooltip

Resolving a remote channel path on Linux can create and validate the socket directory.
Keep an owned copy of the channel path after the listener starts.
The status bar formats its tooltip from that copy during the build.
Closing the listener releases the copy with the rest of the remote state.
