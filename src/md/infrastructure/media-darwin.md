# Media playback on Apple Silicon

Use the built-in AV1 and VP9 decoders and the existing audio decoders on both Linux and macOS. Report the same
software selection that decoder creation uses. Keep H.264 and VA-API on Linux: the Darwin build has no H.264
or HEVC decoder and does not probe for an external library when a page asks about a codec. The H.264 preferences
have no effect on macOS until the build includes a decoder.

For an explicit AAC codec string, only advertise AAC-LC on the built-in backend. Keep the stream's audio
object type distinct from the AAC family name that the demuxer uses.

Use cpal's CoreAudio host. The audio worker opens the stream and owns its start, stop, flush and destruction.
The frame publishes playback changes, then reads bounded position and queue samples. It never waits for a
CoreAudio operation. Keep the stream on the worker even if the decoder fails or the page closes. A stream
that cannot open falls back to the same clocked null output that the explicit `null` preference selects.

When the device rate differs from the stream rate, keep the next sample position across callbacks and refills.
Limit ring consumption to frames already written. Keep any part of the resampling step beyond those frames,
including whole frames, so the next refill stays on the same sampling grid. If there is no sample at the next
position, output silence without taking another step. If a sample has no right neighbour, hold it so the last
frame can drain. Count only source frames removed from the ring in the playback position. A flush, including
the flush on seek, resets the queue, playback position and resampling phase. A pause keeps them.

Use `CLOCK_MONOTONIC` for both Formula playback and Rust audio callback timestamps. The two sides need the same
epoch, including after system sleep. Decoder workers use the standard thread name binding. Their Rust decoders
need no component runtime initialization.

The Darwin archive is `build/native/darwin-arm64/libwren_native.a`. The existing cpal dependency selects CoreAudio
by target, with no Wren Cargo feature. The final link supplies AudioToolbox, AudioUnit and CoreAudio. Opus stays
in the archive through the existing `opus` dependency. Set `LIBOPUS_NO_PKG=1` to choose its bundled source.
The Opus build script defaults to static linkage on macOS. A cross-build from a Linux host also needs
`LIBOPUS_STATIC=1` because the script uses its host to select that default.
Do not fetch a codec or reuse the Linux archive for Darwin.
