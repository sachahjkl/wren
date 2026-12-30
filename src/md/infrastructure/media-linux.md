# H.264 playback on Linux

OpenH264 is the Linux H.264 decoder. A hardware probe cannot establish playback support without a decoder that
can feed the device and return pictures. Report only software decoding.

Resolve the library once on the existing profile worker. The media module reads its own library path
from the startup preferences. Pages cannot query support until that worker finishes.
A detached loader can race both the first page and process shutdown.
Try an absolute preference path first. Look for the optional download beside the executable, independent of
the working directory. Then try the system library names. Reject an opened library without the decoder exports.

Publish the bound library once. Queries and synchronous WebCodecs creation read only the published result.
The library stays loaded until process exit so active decoders and later track changes can use the same
functions. Changes to the library path require a restart.

Automatic and OpenH264 use the same decoder. Off rejects new H.264 sessions. A player keeps the backend choice
it received at creation. MIME and WebCodecs reject profile and level combinations outside the software decoder's
limits. The configuration record and sample checks still decide if a particular stream can decode.
