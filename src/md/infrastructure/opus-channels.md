# Opus channels in the built-in decoder

WebM passes CodecPrivate through. MP4 converts dOps to OpusHead, including the mapping table. Raw Opus
packets without a header require an explicit mono or stereo channel count. A header can supply an
unspecified count. If both counts are present, they must agree.

Family 0 describes mono or stereo. Family 1 describes at most eight output channels, in Vorbis order.
Use the stream count, coupled count and mapping from the header. The mapping can repeat a channel or
assign silence. Permute the mapping before creating libopus so it writes the interleaved channel order
that Wren's stereo mixer expects. Reject unknown families and invalid mappings at decoder creation.
Cap family 1 at eight coded streams, as in the RFC 7845 packet-size calculation. WebCodecs currently
shares this decoder and can call it synchronously. An output map with few speakers must not create
up to 255 decoders.

The locked `opus` crate exposes only single-stream decoding. Call the multistream functions from the
same libopus that the crate links. The decoder owns the native handle. It borrows one packet at a time
and reuses a PCM buffer bounded by the channel count and the 120 ms packet limit. Use the RFC 7845
61,440-byte packet limit so excess packet padding cannot add work to synchronous decoding.

Use the header's exact pre-skip when present. The container's copy passed through nanoseconds and can
lose one sample. Carry stream-start identity with the original packet from the demuxer. A seek or
track change opens Opus with the identity of the selected packet. A new decoder in the middle of
a stream has no pre-skip. Replaying the original packet reapplies pre-skip even if its timestamp is
nonzero. A flush drops pending PCM and codec history. WebCodecs configuration starts a new stream;
its flush drains it and its reset requires reconfiguration.

The player subtracts WebM CodecDelay from coded timestamps. WebM keeps the block timestamp for
buffering and append-window checks. MP4 uses the edit list for its timeline.
Advance the first output timestamp by the number of frames discarded from its packet. This keeps
pre-skip separate from the seek: the player decodes from the declared WebM SeekPreRoll, or at least
80 ms before the target when the container supplies no greater value. The output and capture both
discard the decoded lead-in. MP4 recognizes stream start before it applies the edit list; a fragment
starting beyond decode time zero does not establish a stream start.

An earlier packet can initialize different decoder history and change the PCM at the seek target.
While the source is open, wait until the stored packets reach the pre-roll boundary. Read the
track description, check the boundary and select the start from the same store state. At end of
source, use the packets that are available. If eviction leaves only packets after the boundary,
start at the first one.

## MP4 append window at zero

An MP4 edit can put the first Opus packet before zero. Keep its original PTS, DTS and stream-start flag.
The decoder advances its output PTS by the pre-skip. The player trims any remaining decoded samples before zero.
Moving the coded packet to zero shifts the PCM and applies pre-skip at the wrong time.

Hold a contiguous, bounded prefix from stream start outside the store until a packet reaches audible time.
Until then, the prefix must not create a buffered range or enter the player's decode queue. Limit the prefix
to the largest Opus pre-skip plus 80 ms of decoder history. Clear pending packets on a discontinuity,
parser reset, source or append-window start change, or removal. Use the stream start as the group's only seek
entry before its first audible packet. Removing the range from zero also removes that group's lead-in.

This exception applies to MP4 Opus with the append window starting at zero. Other append windows retain
whole-packet filtering. The player has no per-packet trim boundary for a positive append-window start.
