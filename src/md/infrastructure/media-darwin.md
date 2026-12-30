# Media playback on Apple Silicon

Use the built-in AV1, VP9 and audio decoders on Linux and macOS. On Apple Silicon VideoToolbox handles
HEVC and H.264. A separately installed Cisco OpenH264 decoder can handle software AVC playback.
HEVC still requires its playback setting. Codec queries run on the interface thread. They report the supported
formats without opening a session or claiming hardware acceleration. Only the worker can report the
actual decoder selected for a track.

The synchronous WebCodecs bindings have no playback worker. Keep their support check and decoder
creation restricted to the decoders they can drive. A WebCodecs call must never open a VideoToolbox
session on the interface thread. The player supplies the same plane layout to Metal as to other renderers.
A retained native texture needs a separate lifetime contract and cannot use this path.

For an MP4 query, accept the bare sample entries or a complete codec string. An explicit AVC profile,
constraint byte and level must agree with the SPS parser. HEVC compatibility flags in the string have
the opposite bit order from the configuration record. Accept Main, Main 10 and Main Still Picture,
including compatible streams in the same profile space. The track still needs valid parameter sets.
The bitstream and session decide the actual output depth and dimensions.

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

## Parameter sets and presentation order

VideoToolbox and OpenH264 share record validation. Keep the native session and pixel buffer bindings on macOS.
The portable tests exercise the common parser and plane copy without loading a decoder.

The playback worker validates the track's avcC or hvcC record before it opens a session.
The parameter views borrow the decoder's cloned track and preserve the full NAL units, including emulation prevention.
CoreMedia receives SPS and PPS for AVC, or VPS, SPS and PPS for HEVC, in that order.
An AVC SPS extension is checked separately. HEVC SEI arrays do not form part of the session parameters.
A record can carry several parameter sets. Each PPS must name an SPS in the record.
For HEVC, each SPS must name a VPS in the record. A parameter ID cannot name two different byte sequences.

The SPS determines the output format and the presentation queue depth. Accept progressive 4:2:0 at 8 or 10 bits.
Read the AVC VUI reorder limit when present. Otherwise infer it from the level and coded picture size, unless
the profile constraints specify no reordering. Read the HEVC limit for each temporal sub-layer and take the maximum.
Use the largest depth across the record's SPS units. A missing track prefix size inherits the record's size.

Validate each length and NAL header before sending a sample to the decoder. Accept an in-band parameter set
only if it matches one in the record byte for byte. A change to the format needs a new track and session.
The decoder still validates picture syntax and the parts of the parameter sets that do not describe this contract.

## Software AVC

The Apple software decoder returns the wrong Cr value for a High-profile stream. The same decoded
samples fail in AVAssetReader with no Wren packet or pixel conversion. A different output format
does not repair the samples. Keep the stream, reference pixels and tolerances independent of the decoder.

On macOS, automatic selection keeps a confirmed hardware VideoToolbox session. If High-profile AVC
needs software, prefer Cisco's separately installed decoder when it accepts the track. Without that
installation, use VideoToolbox. A user can select either decoder alone or disable H.264. Explicit
selection must never substitute another decoder. Leave HEVC and the WebCodecs boundary unchanged.
Only a playback worker can load the optional library. A web page cannot choose the path.
Keep the decoder choice in each player's settings. Changing it affects the next playback and cannot
replace a decoder under an existing stream. The playback worker checks the file again before loading it.
The profile worker checks for an installed codec without loading it. Capability queries use the last
verified result when the user requests OpenH264 alone. A missing file never disables automatic playback.
Test the two explicit choices even if the automatic choice succeeds. With a verified installation, check both
AVC profiles against the same FFmpeg probes and replay checks. Without it, verify that the explicit Cisco
choice fails and that VideoToolbox can still open the track. Turning off AVC must leave HEVC available.

Keep the Cisco binary outside the source tree, application, disk image, caches for distribution and
release files. Fetch it directly from Cisco on explicit request. Check the compressed download and
the installed bytes independently. Use a versioned file in the user's Application Support directory.
Keep the provider notice at the controls and the complete terms in `about:licenses` even when offline.
The installed app must work without the development tool. Give Settings > Media an explicit download
button. The command-line tool and the settings worker use the same installer. Opening the page never
fetches a file or loads code. Check local files on a worker. Reject links in the path below the user's
home. Reuse an existing file only if it matches the pin. An atomic rename cannot replace another file.
The app owns the install task. Windows read the result on the next settings frame. The worker borrows
no window and needs no reply to release its resources. Closing one window cannot start a second download.

Validate the AVC configuration before decoding. The SPS supplies coded dimensions, crop, bit depth,
colour and the reference budget. A cropped picture can be smaller than its coded surface. Check both.
Never infer the matrix from the file name. Preserve the track's explicit colour fields and rotation.
On macOS, copy the returned I420 picture to owned, tightly packed NV12 before another decoder call.
Cisco reports visible dimensions and moves its plane pointers to the visible origin. Check the returned
dimensions against the SPS. A second crop can sample outside the native plane. Keep Cisco's single-thread
reference pool within the AVC level's decoded-picture budget plus two work surfaces. Exclude padding and
auxiliary storage from this count. These restrictions do not reduce the formats handled by VideoToolbox.
Reserve space for the SPS and PPS on every access unit. Insert them only before an IDR.
Count bytes after conversion to Annex B. A short length field can expand to a four-byte start code.

OpenH264 returns pictures in display order even with `DecodeFrameNoDelay`. Tag complete access units
with unique numbers. Keep only a bounded set of outstanding numbers, PTS and durations. Match each
output to its own number. A repeated timestamp must not alias an earlier sample. A pending picture
blocks the next push until the player takes it. Pull from the decoder at the end until the tail is empty.
Forcing a flush after each sample exhausts the reference pool in both the Main and High fixtures.
The number of delayed pictures depends on the Cisco version and the stream.
An empty tail with outstanding numbers means pictures were lost. Report the failure until the next seek.
Once a stream drain starts, reopening MediaSource starts a new seek generation at the common clock.
Seek must discard the decoder and rebuild reference pictures from a keyframe. Never reuse the drained
reference pool for dependent pictures. Retained output must survive seek, failure and destruction.

## VideoToolbox session

The H.264 and HEVC playback worker opens, decodes and closes its own session. This session does not
change codec advertisement or WebCodecs. To seek, the worker invalidates the session and opens it again.
If the track's format changes, the player drains the old track before it sends samples to the new session.

Give CoreMedia the validated parameter sets to build its format description. Check both the container
and encoded dimensions before opening the decoder. Request an 8-bit or 10-bit biplanar surface.
Use the compressed format's range and CoreMedia's video-range default. Leave colour attachments to the
pixel buffer reader. Set the hardware preference when opening, then read the actual decoder property.

Copy each access unit into CoreMedia-owned memory. Use the sample's PTS, DTS and duration in nanoseconds.
Keep both asynchronous decompression and temporal processing disabled. Apple guarantees completion
before the call returns with these flags clear. The C callback only records the result and retains the
image. The worker takes that reference on success. A successful call without an image needs an explicit
frame-drop flag. Release an image on every other path.

## Decoded picture order

Keep the session, track, parameter views and picture queue on the player's video worker. Clone the track
before parsing its configuration. The queue holds at most the SPS reorder depth plus one picture.
Choose and retain the first coded sample for each seek generation under the store lock. Repeat the
lookup if the store is empty. A keyframe can have PTS zero and negative DTS, so a zero decode cursor
can skip the keyframe when the worker starts before the first MP4 samples arrive.
Keep the media error message in the page test to distinguish a decode failure from a damaged file.
Insert by presentation time, after existing pictures at the same time. If output is ready, refuse a push
without consuming the input. The player pulls the ready frame and retries the same sample.
A decode or conversion failure must reach `pull` as an error. It cannot look like backpressure.

Drain exposes the entire tail in presentation order. At a track change, finish the previous tail before
submitting the first sample of the new track. A seek discards queued pictures and opens a fresh session
on the same track. Destruction releases only the pictures that have not left the decoder. A frame
already received by the renderer remains valid until its owner releases it.

## Pixel buffers

The worker borrows the retained buffer while it copies the two planes. CoreVideo's 420v and 420f formats map to
NV12; x420 and xf20 map to P010. Reject a format that disagrees with the SPS depth. The pixel format defines the
sample range. Track colour metadata takes precedence where specified; CoreVideo matrix, transfer and primaries
fill gaps. Rotation comes from the track.

Copy the logical surface, without native row padding or extended pixels. Bound each axis to 8192 pixels
to stay within the AV1 and VP9 playback decoders' pixel budget. Keep byte strides and align each P010 chroma
row to a four-byte UV pair. The native clean aperture locates the visible rectangle in this surface. Convert
its lower-left origin to the renderer's top-left origin and keep only whole pixels. With no native aperture,
use the track's coded size if it fits. The display size is not a second crop. Store the crop separately so
the renderer applies it once. Failure leaves an empty frame. The published frame owns only process allocations;
releasing it does not call CoreVideo.

Compare decoder output with FFmpeg at fixed interior probes. Keep the same pixel bounds for hardware
and software. If the High-profile fixture differs, sample the same point on the first native image
before copying, with hardware permitted and explicitly disabled. Both sessions in the Apple Silicon
failure reported software decoding. CoreVideo already returned Cb 42 and Cr 255 at (48, 8).
FFmpeg returns Y 173, Cb 42 and Cr 26 on all 25 pictures, in both planar and biplanar output.
The fixture generator reproduces the same AVC stream after removal of encoder SEI and MP4 packaging.

Check the demuxed configuration and first access unit against their byte ranges in the fixture.
On a pixel failure, compare the same format description and first access unit in two more software
sessions. First set no destination requirements. Then request video-range planar 4:2:0 (`y420`).
Report the actual format and native samples before Wren copies a plane. Correct planar output
links the fault to the biplanar output request. It does not show whether VideoToolbox selected a
different decoder path or converted its output. The same error in planar output rules out a fault
specific to writing biplanar output, but does not identify the shared native step at fault.
An unsupported request or a default that also emits `420v` provides no independent layout comparison.

On the same failure, build a probe sample with the production constructor and copy its complete coded
payload back from CoreMedia. Report whether its format, sample count, size and bytes match the inputs.
A match rules out a changed payload during that construction. Format, timing, attachments and later
decode stages still need comparison.
Map Cr near both quadrant edges as well as inside the failing region. A single value of 255 does not
identify clipping, a chroma reconstruction error or an address error.

Use the full ISO `avc1` sample entry and IDR directly from the fixture as a second native input.
CoreMedia's ISO image description bridge builds the format without Wren's demuxer or parameter-set
parser. Reuse the sample constructor and synchronous software decoder with a `y420` output request.
This keeps the coded bytes, timing and requested layout fixed while changing the format source.
If the output changes, compare the two format descriptions. If it does not, the test still shares
sample construction and Apple decoding. The test never substitutes probe output for the pixel assertions.

The Apple Silicon failure also reproduced Y 173, Cb 42 and Cr 255 with the ISO `avc1` description.
Run the AVFoundation control once from the same existing High-profile chroma failure diagnostic.
Only the Darwin media test links AVFoundation. The test runner's 60-second selection deadline also bounds
the synchronous asset reader and decoder calls. The control reports observations without changing the assertions.

Open the local `quad.mp4` with `AVURLAsset` and use nil output settings for the coded read.
Allow up to eight buffers so segment markers can precede the first access unit.
Skip only ready, empty buffers that have no samples or carry a recognized marker attachment.
Stop at a permanent empty-media marker, a reader error or the first unexpected buffer.
Compare all 756 bytes of the first coded packet at file offset 1176, including the NAL length fields.
Report its DTS, PTS and output PTS if the bytes match. Accept track PTS zero or the fixture's media PTS
of 1024/12288. The edit list maps that media time to track zero.
Pass the unchanged sample and its format description to a fresh VideoToolbox session.
Disable hardware decoding, request `y420` and pass zero decode flags.
This keeps the decoder request comparable and bypasses Wren's demuxer and format and sample constructors.

Start a separate reader requesting `420v`. Inspect the image at PTS zero within the fixture's 25 samples.
Report the actual layout and the native Y, Cb and Cr at the original luma probe in both paths.
AVAssetReader does not identify its decoder. Its output alone cannot distinguish software from hardware.

## HEVC fixtures

Use the four quadrants of the H.264 reference in two silent HEVC MP4 files.
The `hvc1` sample entry puts the parameter sets in `hvcC`, as the Apple decoder path expects.
Main exercises an 8-bit NV12 output request. Main 10 exercises a 10-bit P010 output request.
Both streams use 4:2:0 and B-frames so tests can check output in presentation order.

Use 320 × 180 so each quadrant is large enough for an interior sample on Apple Silicon.
Encode one second at 25 frames per second to cover reordering with a small file.
Convert the RGB quadrants to BT.709 video-range YUV before encoding.
Signal the same matrix, primaries, transfer and range in the bitstream and container.

Use `wrentool gen video-fixtures -HevcOnly` on a host with FFmpeg and libx265.
Set `WREN_REPO` to an existing private directory to stage the two files under `examples/site/media/video`.
Use one encoder thread and omit encoder identification and wall-clock metadata for repeatable bytes with the same tools.
The tests read the committed files. They need no encoder at runtime.
