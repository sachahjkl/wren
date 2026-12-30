//! Audio decoding for the media player (src/media/audio_decode_rust.fm): Symphonia for AAC-LC, MP3, FLAC, Vorbis
//! and PCM, and Xiph's libopus for Opus. The decoder takes coded frames (one access unit at a time, as the container
//! stored them) and returns interleaved 32-bit float PCM, the format the output wants.
//!
//! One decoder decodes one track; the track's codec and its private data (the AudioSpecificConfig of AAC, the OpusHead
//! of Opus, the FLAC STREAMINFO, Vorbis' setup headers) come from the container. Symphonia decoders are packet based:
//! we drive them without its format readers, since Wren's container parsers (mp4.fm, webm.fm) already split the
//! stream into samples. The player decodes on its audio worker. Each decoder owns its state.

use std::ffi::{c_int, c_void};
use std::ptr::NonNull;

use symphonia::core::audio::{AudioBufferRef, Signal};
use symphonia::core::codecs::{CodecParameters, Decoder as SymDecoder, DecoderOptions, CODEC_TYPE_AAC, CODEC_TYPE_FLAC, CODEC_TYPE_MP3, CODEC_TYPE_PCM_S16LE, CODEC_TYPE_VORBIS};
use symphonia::core::formats::Packet;

use crate::{ERR_CORRUPT, ERR_UNSUPPORTED};

pub const AGAIN: i32 = 1;

/// The codecs the audio path accepts, the same numbers as `media.Codec` on the Odin side (types.odin). Only the audio
/// ones reach here.
pub const CODEC_AAC: u32 = 6;
pub const CODEC_OPUS: u32 = 7;
pub const CODEC_VORBIS: u32 = 8;
pub const CODEC_MP3: u32 = 9;
pub const CODEC_FLAC: u32 = 10;
pub const CODEC_PCM: u32 = 11;

/// One decoded block, interleaved 32-bit float, read by the Odin side and copied into an `Audio_Block`. The samples
/// live in the decoder until the next `get` or until it is dropped.
#[repr(C)]
pub struct Block {
    pub pts: i64,
    pub frames: u32,
    pub channels: u32,
    pub rate: u32,
    pub samples: *const f32, // frames * channels, owned by the decoder
}

/// A track's decoder: Symphonia for most codecs, libopus for Opus.
pub enum Decoder {
    Sym(SymState),
    Opus(OpusState),
}

pub struct SymState {
    dec: Box<dyn SymDecoder>,
    rate: u32,
    channels: u32,
    out: Vec<f32>,   // the last block, interleaved f32; kept until the next get
    last_pts: i64,
}

pub struct OpusState {
    dec: OpusDecoder,
    channels: usize,
    skip_remaining: usize,
    out: Vec<f32>,
    last_pts: i64,
}

const OPUS_RATE: u32 = 48_000;
const NANOSECONDS_PER_SECOND: i64 = 1_000_000_000;
// RFC 6716 limits decoded audio in one packet to 120 ms.
const OPUS_MAX_FRAMES: usize = OPUS_RATE as usize * 120 / 1000;
// RFC 7845 uses eight streams and 61,440 bytes as practical limits for family 1 packets.
const OPUS_MAX_STREAMS: u8 = 8;
const OPUS_MAX_PACKET_BYTES: usize = 61_440;
const OPUS_HEAD_SIZE: usize = 19;
// RFC 7845 limits family 1 to eight output channels.
const OPUS_MAX_CHANNELS: usize = 8;
const OPUS_SILENT_CHANNEL: u8 = 255;
// Public decoder control request from opus_defines.h.
const OPUS_RESET_STATE: c_int = 4028;

enum OpusDecoder {
    Single(opus::Decoder),
    Multi(MultistreamDecoder),
}

struct MultistreamDecoder(NonNull<c_void>);

// libopus keeps decoder state in the owned handle. Calls require exclusive access.
unsafe impl Send for MultistreamDecoder {}

// opus 0.3 exposes only single-stream decoding. These functions are in the same libopus
// already linked by the crate. Keep one owner for each multistream decoder.
extern "C" {
    fn opus_multistream_decoder_create(
        rate: i32,
        channels: c_int,
        streams: c_int,
        coupled: c_int,
        mapping: *const u8,
        error: *mut c_int,
    ) -> *mut c_void;
    fn opus_multistream_decode_float(
        decoder: *mut c_void,
        packet: *const u8,
        length: i32,
        pcm: *mut f32,
        frames: c_int,
        fec: c_int,
    ) -> c_int;
    fn opus_multistream_decoder_ctl(decoder: *mut c_void, request: c_int, ...) -> c_int;
    fn opus_multistream_decoder_destroy(decoder: *mut c_void);
}

impl Drop for MultistreamDecoder {
    fn drop(&mut self) {
        unsafe { opus_multistream_decoder_destroy(self.0.as_ptr()) };
    }
}

fn codec_type(codec: u32) -> Option<symphonia::core::codecs::CodecType> {
    Some(match codec {
        CODEC_AAC => CODEC_TYPE_AAC,
        CODEC_MP3 => CODEC_TYPE_MP3,
        CODEC_FLAC => CODEC_TYPE_FLAC,
        CODEC_VORBIS => CODEC_TYPE_VORBIS,
        CODEC_PCM => CODEC_TYPE_PCM_S16LE,
        _ => return None,
    })
}

impl Decoder {
    /// Makes a decoder for a track. `config` is the codec private data as the container stored it (may be empty for
    /// MP3 and raw PCM). `rate` and `channels` come from the container's header (0 when it does not say).
    pub fn open(codec: u32, config: &[u8], rate: u32, channels: u32, pre_skip: u32, stream_start: bool) -> Result<Box<Decoder>, i32> {
        if codec == CODEC_OPUS {
            return Ok(Box::new(Decoder::Opus(OpusState::open(config, channels, pre_skip, stream_start)?)));
        }
        let ct = codec_type(codec).ok_or(ERR_UNSUPPORTED)?;
        let mut params = CodecParameters::new();
        params.for_codec(ct);
        if rate != 0 {
            params.with_sample_rate(rate);
        }
        if !config.is_empty() {
            params.with_extra_data(config.to_vec().into_boxed_slice());
        }
        let dec = symphonia::default::get_codecs()
            .make(&params, &DecoderOptions::default())
            .map_err(|_| ERR_UNSUPPORTED)?;
        let r = dec.codec_params().sample_rate.unwrap_or(rate);
        let c = dec
            .codec_params()
            .channels
            .map(|c| c.count() as u32)
            .unwrap_or(if channels == 0 { 2 } else { channels });
        Ok(Box::new(Decoder::Sym(SymState {
            dec,
            rate: if r == 0 { 48_000 } else { r },
            channels: if c == 0 { 2 } else { c },
            out: Vec::new(),
            last_pts: 0,
        })))
    }

    /// Takes one coded frame. AGAIN: output is waiting, take it first (only Opus).
    pub fn send(&mut self, data: &[u8], pts: i64) -> Result<i32, i32> {
        match self {
            Decoder::Sym(s) => {
                let packet = Packet::new_from_slice(0, pts.max(0) as u64, 0, data);
                match s.dec.decode(&packet) {
                    Ok(buf) => {
                        interleave(buf, &mut s.out);
                        s.last_pts = pts;
                        Ok(0)
                    }
                    // A bad frame is dropped; the stream recovers at the next one (as browsers do).
                    Err(symphonia::core::errors::Error::DecodeError(_)) => {
                        s.out.clear();
                        Ok(0)
                    }
                    Err(_) => Err(ERR_CORRUPT),
                }
            }
            Decoder::Opus(o) => {
                if !o.out.is_empty() {
                    return Ok(AGAIN);
                }
                o.decode(data, pts)?;
                Ok(0)
            }
        }
    }

    /// The last decoded block, or AGAIN when nothing is ready.
    pub fn get(&mut self, out: &mut Block) -> Result<i32, i32> {
        match self {
            Decoder::Sym(s) => {
                if s.out.is_empty() {
                    return Ok(AGAIN);
                }
                out.pts = s.last_pts;
                out.channels = s.channels;
                out.rate = s.rate;
                out.frames = (s.out.len() / s.channels.max(1) as usize) as u32;
                out.samples = s.out.as_ptr();
                Ok(0)
            }
            Decoder::Opus(o) => {
                if o.out.is_empty() {
                    return Ok(AGAIN);
                }
                out.pts = o.last_pts;
                out.channels = o.channels as u32;
                out.rate = OPUS_RATE;
                out.frames = (o.out.len() / o.channels) as u32;
                out.samples = o.out.as_ptr();
                Ok(0)
            }
        }
    }

    /// Marks the last block consumed.
    pub fn taken(&mut self) {
        match self {
            Decoder::Sym(s) => s.out.clear(),
            Decoder::Opus(o) => o.out.clear(),
        }
    }

    pub fn flush(&mut self) {
        match self {
            Decoder::Sym(s) => {
                s.dec.reset();
                s.out.clear();
            }
            Decoder::Opus(o) => {
                match &mut o.dec {
                    OpusDecoder::Single(dec) => {
                        let _ = dec.reset_state();
                    }
                    OpusDecoder::Multi(dec) => unsafe {
                        opus_multistream_decoder_ctl(dec.0.as_ptr(), OPUS_RESET_STATE);
                    },
                }
                o.out.clear();
                o.skip_remaining = 0;
            }
        }
    }
}

impl OpusState {
    fn open(config: &[u8], container_channels: u32, container_pre_skip: u32, stream_start: bool) -> Result<Self, i32> {
        let (channels, pre_skip, family) = if config.is_empty() {
            if container_pre_skip > u16::MAX as u32 {
                return Err(ERR_UNSUPPORTED);
            }
            (container_channels as usize, container_pre_skip as usize, 0)
        } else {
            // Version 1 uses the low nibble for backward-compatible minor revisions.
            if config.len() < OPUS_HEAD_SIZE || !config.starts_with(b"OpusHead") || config[8] >> 4 != 0 {
                return Err(ERR_UNSUPPORTED);
            }
            let channels = config[9];
            if container_channels != 0 && container_channels != u32::from(channels) {
                return Err(ERR_UNSUPPORTED);
            }
            let pre_skip = u16::from_le_bytes([config[10], config[11]]);
            (usize::from(channels), usize::from(pre_skip), config[18])
        };
        let dec = match (family, channels) {
            (0, 1 | 2) => {
                if config.len() > OPUS_HEAD_SIZE && config[8] <= 1 {
                    return Err(ERR_UNSUPPORTED);
                }
                let layout = if channels == 1 { opus::Channels::Mono } else { opus::Channels::Stereo };
                OpusDecoder::Single(opus::Decoder::new(OPUS_RATE, layout).map_err(|_| ERR_UNSUPPORTED)?)
            }
            (1, 1..=OPUS_MAX_CHANNELS) => OpusDecoder::Multi(Self::open_multistream(config, channels)?),
            _ => return Err(ERR_UNSUPPORTED),
        };
        Ok(Self {
            dec,
            channels,
            skip_remaining: if stream_start { pre_skip } else { 0 },
            out: Vec::new(),
            last_pts: 0,
        })
    }

    fn open_multistream(config: &[u8], channels: usize) -> Result<MultistreamDecoder, i32> {
        let [streams, coupled, rest @ ..] = &config[OPUS_HEAD_SIZE..] else {
            return Err(ERR_UNSUPPORTED);
        };
        let mapping = rest.get(..channels).ok_or(ERR_UNSUPPORTED)?;
        if *streams == 0
            || *streams > OPUS_MAX_STREAMS
            || coupled > streams
            || (config[8] <= 1 && rest.len() != channels)
        {
            return Err(ERR_UNSUPPORTED);
        }
        let coded_channels = *streams + *coupled;
        if mapping.iter().any(|&entry| entry != OPUS_SILENT_CHANNEL && entry >= coded_channels) {
            return Err(ERR_UNSUPPORTED);
        }

        // Convert Vorbis speaker order to the order used by media.downmix_to_stereo.
        // For 6.1, the single rear-center speaker precedes the side speakers.
        let order: &[usize] = match channels {
            3 => &[0, 2, 1],
            5 => &[0, 2, 1, 3, 4],
            6 => &[0, 2, 1, 5, 3, 4],
            7 => &[0, 2, 1, 6, 5, 3, 4],
            8 => &[0, 2, 1, 7, 5, 6, 3, 4],
            _ => &[0, 1, 2, 3], // mono, stereo and quad already match
        };
        let mut output_mapping = [0; OPUS_MAX_CHANNELS];
        for (output, &input) in output_mapping.iter_mut().zip(&order[..channels]) {
            *output = mapping[input];
        }
        // libopus copies the mapping during creation. A null result owns no decoder.
        let decoder = unsafe {
            opus_multistream_decoder_create(
                OPUS_RATE as i32,
                channels as c_int,
                c_int::from(*streams),
                c_int::from(*coupled),
                output_mapping.as_ptr(),
                std::ptr::null_mut(),
            )
        };
        NonNull::new(decoder).map(MultistreamDecoder).ok_or(ERR_UNSUPPORTED)
    }

    fn decode(&mut self, packet: &[u8], pts: i64) -> Result<(), i32> {
        // An empty packet requests loss concealment. An oversized packet can carry excess padding.
        if packet.is_empty() || packet.len() > OPUS_MAX_PACKET_BYTES {
            return Err(ERR_CORRUPT);
        }
        self.out.resize(OPUS_MAX_FRAMES * self.channels, 0.0);
        let decoded = match &mut self.dec {
            OpusDecoder::Single(dec) => dec.decode_float(packet, &mut self.out, false).ok(),
            OpusDecoder::Multi(dec) => {
                // The buffer has room for OPUS_MAX_FRAMES frames of the configured channel count.
                let frames = unsafe {
                    opus_multistream_decode_float(
                        dec.0.as_ptr(),
                        packet.as_ptr(),
                        packet.len() as i32,
                        self.out.as_mut_ptr(),
                        OPUS_MAX_FRAMES as c_int,
                        0,
                    )
                };
                usize::try_from(frames).ok()
            }
        };
        let Some(frames) = decoded.filter(|&frames| frames <= OPUS_MAX_FRAMES) else {
            self.out.clear();
            return Err(ERR_CORRUPT);
        };

        let skipped = frames.min(self.skip_remaining);
        self.skip_remaining -= skipped;
        self.out.truncate(frames * self.channels);
        if skipped != 0 {
            self.out.copy_within(skipped * self.channels.., 0);
            self.out.truncate((frames - skipped) * self.channels);
        }
        self.last_pts = pts.saturating_add(skipped as i64 * NANOSECONDS_PER_SECOND / i64::from(OPUS_RATE));
        Ok(())
    }
}

/// Copies a Symphonia buffer of any sample format into interleaved f32 in `out`.
fn interleave(buf: AudioBufferRef, out: &mut Vec<f32>) {
    use symphonia::core::audio::AudioBufferRef::*;
    let spec = buf.spec();
    let channels = spec.channels.count();
    let frames = buf.frames();
    out.clear();
    out.resize(frames * channels, 0.0);
    macro_rules! copy_planes {
        ($b:expr, $conv:expr) => {{
            for ch in 0..channels {
                let plane = $b.chan(ch);
                for f in 0..frames {
                    out[f * channels + ch] = $conv(plane[f]);
                }
            }
        }};
    }
    match buf {
        F32(b) => copy_planes!(b, |x: f32| x),
        F64(b) => copy_planes!(b, |x: f64| x as f32),
        S32(b) => copy_planes!(b, |x: i32| x as f32 / i32::MAX as f32),
        U32(b) => copy_planes!(b, |x: u32| (x as f64 - 2_147_483_648.0) as f32 / 2_147_483_648.0),
        S24(b) => copy_planes!(b, |x: symphonia::core::sample::i24| x.inner() as f32 / 8_388_608.0),
        U24(b) => copy_planes!(b, |x: symphonia::core::sample::u24| (x.inner() as f32 - 8_388_608.0) / 8_388_608.0),
        S16(b) => copy_planes!(b, |x: i16| x as f32 / 32_768.0),
        U16(b) => copy_planes!(b, |x: u16| (x as f32 - 32_768.0) / 32_768.0),
        S8(b) => copy_planes!(b, |x: i8| x as f32 / 128.0),
        U8(b) => copy_planes!(b, |x: u8| (x as f32 - 128.0) / 128.0),
    }
}

/// # Safety
/// `handle` comes from `wm_audio_open` and is released once.
pub unsafe fn close(handle: *mut c_void) {
    if handle.is_null() {
        return;
    }
    drop(Box::from_raw(handle as *mut Decoder));
}

/// Whether a codec can be decoded here (asked before a source is accepted). Opus and the Symphonia codecs; everything
/// else falls to the system (none on Linux yet) or is refused.
pub fn supported(codec: u32) -> bool {
    codec == CODEC_OPUS || codec_type(codec).is_some()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::TAU;

    // Use 20 ms frames, a duration accepted by both Opus encoders.
    const PACKET_MILLISECONDS: usize = 20;
    const PACKET_FRAMES: usize = OPUS_RATE as usize * PACKET_MILLISECONDS / 1000;
    // Each Opus frame can carry 1275 bytes. Allow room for the TOC and self-delimited lengths.
    const PACKET_BYTES_PER_STREAM: usize = 1275 + 3;
    // These tones are distinct even over the last 10 ms of one decoded packet.
    const FREQUENCIES: [f32; 6] = [300.0, 500.0, 700.0, 900.0, 1100.0, 1300.0];
    // Leave headroom for the lossy codec's overshoot.
    const TONE_AMPLITUDE: f32 = 0.3;
    // Allow leakage from lossy coding while requiring the expected tone to dominate.
    const MINIMUM_TONE_RATIO: f32 = 4.0;
    // OPUS_APPLICATION_AUDIO in opus_defines.h.
    const OPUS_APPLICATION_AUDIO: c_int = 2049;

    extern "C" {
        fn opus_multistream_encoder_create(
            rate: i32,
            channels: c_int,
            streams: c_int,
            coupled: c_int,
            mapping: *const u8,
            application: c_int,
            error: *mut c_int,
        ) -> *mut c_void;
        fn opus_multistream_encode_float(
            encoder: *mut c_void,
            pcm: *const f32,
            frames: c_int,
            packet: *mut u8,
            capacity: i32,
        ) -> c_int;
        fn opus_multistream_encoder_destroy(encoder: *mut c_void);
    }

    fn head(channels: u8, pre_skip: u16, family: u8) -> Vec<u8> {
        let mut bytes = b"OpusHead".to_vec();
        bytes.extend([1, channels]);
        bytes.extend(pre_skip.to_le_bytes());
        bytes.extend(OPUS_RATE.to_le_bytes());
        bytes.extend([0, 0, family]); // Zero output gain, then channel mapping family.
        bytes
    }

    fn tones(channels: usize) -> Vec<f32> {
        (0..PACKET_FRAMES)
            .flat_map(|frame| {
                FREQUENCIES[..channels].iter().map(move |&frequency| {
                    TONE_AMPLITUDE * (TAU * frequency * frame as f32 / OPUS_RATE as f32).sin()
                })
            })
            .collect()
    }

    fn single_packet(channels: opus::Channels) -> Vec<u8> {
        let mut encoder = opus::Encoder::new(OPUS_RATE, channels, opus::Application::Audio).unwrap();
        let mut packet = vec![0; PACKET_BYTES_PER_STREAM];
        let length = encoder.encode_float(&tones(channels as usize), &mut packet).unwrap();
        packet.truncate(length);
        packet
    }

    fn multistream_packet(streams: u8, coupled: u8, mapping: &[u8]) -> Vec<u8> {
        let input = tones(mapping.len());
        let mut packet = vec![0; usize::from(streams) * PACKET_BYTES_PER_STREAM];
        let length = unsafe {
            let encoder = opus_multistream_encoder_create(
                OPUS_RATE as i32, mapping.len() as c_int, streams.into(), coupled.into(),
                mapping.as_ptr(), OPUS_APPLICATION_AUDIO, std::ptr::null_mut(),
            );
            assert!(!encoder.is_null());
            let length = opus_multistream_encode_float(
                encoder, input.as_ptr(), PACKET_FRAMES as c_int, packet.as_mut_ptr(), packet.len() as i32,
            );
            opus_multistream_encoder_destroy(encoder);
            length
        };
        assert!(length > 0);
        packet.truncate(length as usize);
        packet
    }

    fn empty_block() -> Block {
        Block { pts: 0, frames: 0, channels: 0, rate: 0, samples: std::ptr::null() }
    }

    fn get_samples(decoder: &mut Decoder, pts: i64, channels: usize, frames: usize) -> Vec<f32> {
        let mut block = empty_block();
        assert_eq!(decoder.get(&mut block), Ok(0));
        assert_eq!(block.pts, pts);
        assert_eq!(block.rate, OPUS_RATE);
        assert_eq!(block.channels as usize, channels);
        assert_eq!(block.frames as usize, frames);
        // The decoder keeps this block alive until it is taken.
        unsafe { std::slice::from_raw_parts(block.samples, frames * channels).to_vec() }
    }

    fn assert_tones(samples: &[f32], speaker_order: &[usize]) {
        let channels = speaker_order.len();
        for (channel, &expected) in speaker_order.iter().enumerate() {
            let strengths: Vec<_> = FREQUENCIES[..channels].iter().map(|&frequency| {
                // Skip encoder startup and use both phases so codec delay does not affect the test.
                let (sine, cosine) = samples.chunks_exact(channels).skip(PACKET_FRAMES / 2)
                    .enumerate().fold((0.0, 0.0), |(sine, cosine), (frame, sample)| {
                        let phase = TAU * frequency * frame as f32 / OPUS_RATE as f32;
                        (sine + sample[channel] * phase.sin(), cosine + sample[channel] * phase.cos())
                    });
                sine.hypot(cosine)
            }).collect();
            for (tone, &strength) in strengths.iter().enumerate() {
                if tone != expected {
                    assert!(
                        strengths[expected] > MINIMUM_TONE_RATIO * strength,
                        "channel {channel}: {strengths:?}"
                    );
                }
            }
        }
    }

    #[test]
    fn opus_family_zero_and_headerless_mono_and_stereo() {
        for layout in [opus::Channels::Mono, opus::Channels::Stereo] {
            let channels = layout as usize;
            let packet = single_packet(layout);
            let description = head(channels as u8, 0, 0);
            for (config, declared) in [(&[][..], channels as u32), (&description[..], 0)] {
                let mut decoder = Decoder::open(CODEC_OPUS, config, 44_100, declared, 0, true).unwrap();
                assert_eq!(decoder.send(&packet, 0), Ok(0));
                let samples = get_samples(&mut decoder, 0, channels, PACKET_FRAMES);
                assert!(samples.iter().any(|&sample| sample != 0.0));
                assert_tones(&samples, &[0, 1][..channels]);
                assert_eq!(decoder.send(&packet, 1), Ok(AGAIN));
                decoder.taken();
                assert_eq!(decoder.get(&mut empty_block()), Ok(AGAIN));
            }
        }
    }

    #[test]
    fn opus_family_one_quad_and_surround_keep_distinct_speakers() {
        for (streams, coupled, mapping, order) in [
            (3, 1, &[2, 0, 3, 1][..], &[0, 1, 2, 3][..]),
            (4, 2, &[0, 4, 1, 2, 3, 5][..], &[0, 2, 1, 5, 3, 4][..]),
        ] {
            let channels = mapping.len();
            let mut description = head(channels as u8, 0, 1);
            description.extend([streams, coupled]);
            description.extend(mapping);
            let packet = multistream_packet(streams, coupled, mapping);
            let mut decoder = Decoder::open(CODEC_OPUS, &description, 0, channels as u32, 0, true).unwrap();
            assert_eq!(decoder.send(&packet, 0), Ok(0));
            let output = get_samples(&mut decoder, 0, channels, PACKET_FRAMES);
            assert_tones(&output, order);
        }
    }

    #[test]
    fn opus_family_one_mapping_can_repeat_and_mute_channels() {
        let packet = multistream_packet(1, 1, &[0, 1]);
        let mut description = head(4, 0, 1);
        description.extend([1, 1, 0, 1, 0, OPUS_SILENT_CHANNEL]);
        let mut decoder = Decoder::open(CODEC_OPUS, &description, 0, 4, 0, true).unwrap();
        assert_eq!(decoder.send(&packet, 0), Ok(0));
        let samples = get_samples(&mut decoder, 0, 4, PACKET_FRAMES);
        assert!(samples.chunks_exact(4).any(|frame| frame[0] != 0.0));
        for frame in samples.chunks_exact(4) {
            assert_eq!(frame[0], frame[2]);
            assert_eq!(frame[3], 0.0);
        }
    }

    #[test]
    fn opus_rejects_missing_inconsistent_and_malformed_channel_metadata() {
        let mut quad = head(4, 0, 1);
        quad.extend([2, 2, 0, 1, 2, 3]);
        for length in 0..quad.len() {
            assert!(matches!(Decoder::open(CODEC_OPUS, &quad[..length], 0, 4, 0, true), Err(ERR_UNSUPPORTED)));
        }
        for (offset, value) in [
            (0, b'X'), (8, 16), (9, 0), (9, 9), (18, 0), (18, 255),
            (19, 0), (19, 1), (19, OPUS_MAX_STREAMS + 1), (21, 4),
        ] {
            let mut malformed = quad.clone();
            malformed[offset] = value;
            assert!(matches!(Decoder::open(CODEC_OPUS, &malformed, 0, 0, 0, true), Err(ERR_UNSUPPORTED)),
                "OpusHead byte {offset} = {value}");
        }
        assert!(matches!(Decoder::open(CODEC_OPUS, &quad, 0, 2, 0, true), Err(ERR_UNSUPPORTED)));
        assert!(matches!(Decoder::open(CODEC_OPUS, &[], 0, 0, 0, true), Err(ERR_UNSUPPORTED)));
        assert!(matches!(Decoder::open(CODEC_OPUS, &head(2, 0, 0)[..18], 0, 2, 0, true), Err(ERR_UNSUPPORTED)));
    }

    #[test]
    fn opus_truncated_multistream_packet_leaves_no_output() {
        let mapping = [0, 1, 2, 3];
        let mut description = head(4, 0, 1);
        description.extend([2, 2]);
        description.extend(mapping);
        let packet = multistream_packet(2, 2, &mapping);
        let mut decoder = Decoder::open(CODEC_OPUS, &description, 0, 4, 0, true).unwrap();
        // One byte cannot contain both self-delimited streams.
        for length in [0, 1] {
            assert_eq!(decoder.send(&packet[..length], 0), Err(ERR_CORRUPT));
            assert_eq!(decoder.get(&mut empty_block()), Ok(AGAIN));
        }
        assert_eq!(decoder.send(&packet, 0), Ok(0));
        get_samples(&mut decoder, 0, 4, PACKET_FRAMES);
    }

    #[test]
    fn opus_maximum_duration_packet_fits_output() {
        let frame = single_packet(opus::Channels::Stereo);
        let frames_per_packet = OPUS_MAX_FRAMES / PACKET_FRAMES;
        let input = vec![frame.as_slice(); frames_per_packet];
        let mut packet = vec![0; PACKET_BYTES_PER_STREAM * frames_per_packet];
        let length = opus::Repacketizer::new().unwrap().combine(&input, &mut packet).unwrap();
        let mut decoder = Decoder::open(CODEC_OPUS, &head(2, 0, 0), 0, 2, 0, true).unwrap();
        assert_eq!(decoder.send(&packet[..length], 0), Ok(0));
        get_samples(&mut decoder, 0, 2, OPUS_MAX_FRAMES);
    }

    #[test]
    fn opus_bounds_packet_padding() {
        let frame = single_packet(opus::Channels::Mono);
        let mut decoder = Decoder::open(CODEC_OPUS, &head(1, 0, 0), 0, 1, 0, true).unwrap();
        for (size, result) in [(OPUS_MAX_PACKET_BYTES + 1, Err(ERR_CORRUPT)), (OPUS_MAX_PACKET_BYTES, Ok(0))] {
            let mut packet = vec![0; size];
            packet[..frame.len()].copy_from_slice(&frame);
            opus::packet::pad(&mut packet, frame.len()).unwrap();
            assert_eq!(decoder.send(&packet, 0), result);
        }
        get_samples(&mut decoder, 0, 1, PACKET_FRAMES);
    }

    #[test]
    fn opus_seek_uses_explicit_stream_start_and_preserves_packet_time() {
        let mapping = [0, 1, 2, 3];
        let packet = multistream_packet(2, 2, &mapping);
        // Skip a whole packet plus one frame to check both carry and interleaved trimming.
        let pre_skip = PACKET_FRAMES + 1;
        let mut description = head(4, pre_skip as u16, 1);
        description.extend([2, 2]);
        description.extend(mapping);
        let open = |start| Decoder::open(CODEC_OPUS, &description, 0, 4, pre_skip as u32 - 1, start).unwrap();
        let mut decoder = open(true);
        let start = -1; // A stream's first timestamp need not be zero.
        let second = start + PACKET_FRAMES as i64 * NANOSECONDS_PER_SECOND / i64::from(OPUS_RATE);
        let after_skip = second + NANOSECONDS_PER_SECOND / i64::from(OPUS_RATE);
        assert_eq!(decoder.send(&packet, start), Ok(0));
        assert_eq!(decoder.get(&mut empty_block()), Ok(AGAIN));
        assert_eq!(decoder.send(&packet, second), Ok(0));
        let first = get_samples(&mut decoder, after_skip, 4, PACKET_FRAMES - 1);

        let mut fresh_seek = open(false);
        assert_eq!(fresh_seek.send(&packet, second), Ok(0));
        let after_seek = get_samples(&mut fresh_seek, second, 4, PACKET_FRAMES);

        decoder.flush();
        assert_eq!(decoder.get(&mut empty_block()), Ok(AGAIN));
        assert_eq!(decoder.send(&packet, second), Ok(0));
        assert_eq!(after_seek, get_samples(&mut decoder, second, 4, PACKET_FRAMES));

        let mut decoder = open(true);
        assert_eq!(decoder.send(&packet, start), Ok(0));
        assert_eq!(decoder.get(&mut empty_block()), Ok(AGAIN));
        assert_eq!(decoder.send(&packet, second), Ok(0));
        assert_eq!(first, get_samples(&mut decoder, after_skip, 4, PACKET_FRAMES - 1));
    }
}
