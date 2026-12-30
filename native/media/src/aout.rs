//! Audio output for the media player: cpal uses ALSA on Linux and CoreAudio on macOS.
//! The player writes interleaved stereo float PCM and reads the playback position, as with WASAPI.
//! cpal owns a device thread; its data callback pulls from a ring
//! this code fills, counts the source frames it consumed (silence while the ring is empty does not count), and the
//! media clock follows that count.
//!
//! The stream is always stereo float32 at the rate the output was opened with. cpal picks a device configuration whose
//! sample rate matches when it can; when the device's only rate differs, a linear resampler converts (the player opens
//! at the media's rate, so a resample is the exception, not the rule).

use std::cell::Cell;
use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use cpal::{ErrorKind, Sample, SampleFormat};

const CHANNELS: usize = 2;
const NANOS_PER_SECOND: i64 = 1_000_000_000;

/// The shared state between the player's threads and the cpal callback. The ring holds half a second of stereo frames.
struct Shared {
    ring: Mutex<Ring>,
    // Position published for the reader: source frames consumed since the last flush and their monotonic timestamp.
    pos_frames: AtomicI64,
    pos_at: AtomicI64,
    queued: AtomicI64,
    gain: AtomicU32,  // f32 bits
    failed: AtomicBool,
    // the device rate (may differ from the stream rate: then the callback resamples)
    device_rate: u32,
    stream_rate: u32,
}

struct Ring {
    buf: Vec<f32>, // capacity * CHANNELS
    capacity: usize,
    rd: i64, // frames consumed by the device, monotonic within a flush epoch
    wr: i64, // frames written by the player
    // The next sample can lie past the end of the queue, including by whole frames.
    resample_pos: f64,
    playing: bool,
}

pub struct Output {
    shared: Arc<Shared>,
    // The FFI calls stream control and destruction only on the audio worker.
    // Other threads only query or update atomic fields in Shared.
    stream: cpal::Stream,
    device_started: Cell<bool>,
}

// Why Output::open failed (wm_aout_open's answer): the host has no default output device, the device offers no
// configuration, or the stream could not be built.
pub const OPEN_NO_DEVICE: i32 = 1;
pub const OPEN_NO_CONFIG: i32 = 2;
pub const OPEN_NO_STREAM: i32 = 3;

// How good an output configuration is for us (lower is better), None when the stream cannot write its sample format:
// float first (no conversion), then 16-bit; exactly our channels before more of them (the extra ones get silence).
fn config_rank(format: SampleFormat, channels: u16) -> Option<u32> {
    let f = match format {
        SampleFormat::F32 => 0,
        SampleFormat::I16 => 1,
        SampleFormat::U16 => 2,
        _ => return None,
    };
    Some(f * 2 + u32::from(channels as usize != CHANNELS))
}

fn mono_ns() -> i64 {
    // Formula's playback clock must read the same epoch.
    let mut ts = libc::timespec { tv_sec: 0, tv_nsec: 0 };
    // SAFETY: a valid timespec slot.
    unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut ts) };
    ts.tv_sec as i64 * NANOS_PER_SECOND + ts.tv_nsec as i64
}

fn report_stream_error(failed: &AtomicBool, kind: ErrorKind) {
    // CPAL reports these events while the stream remains usable.
    if !matches!(kind, ErrorKind::Xrun | ErrorKind::DeviceChanged | ErrorKind::RealtimeDenied) {
        failed.store(true, Ordering::Release);
    }
}

impl Output {
    pub fn open(rate: u32) -> Result<Box<Output>, i32> {
        let host = cpal::default_host();
        let device = host.default_output_device().ok_or(OPEN_NO_DEVICE)?;
        // A configuration at our rate in a sample format the stream below writes, the best by `config_rank` (float, then
        // exactly our two channels); else the device's default. The first range that fit was taken before: through
        // PipeWire's ALSA plugin that is an 8-bit or 32-bit integer one, which no stream here writes, and every video
        // played without sound.
        let mut chosen: Option<cpal::SupportedStreamConfig> = None;
        let mut best = u32::MAX;
        if let Ok(ranges) = device.supported_output_configs() {
            for r in ranges {
                if r.channels() as usize >= CHANNELS && r.min_sample_rate() <= rate && r.max_sample_rate() >= rate {
                    if let Some(rank) = config_rank(r.sample_format(), r.channels()) {
                        if rank < best {
                            best = rank;
                            chosen = Some(r.with_sample_rate(rate));
                        }
                    }
                }
            }
        }
        let supported = match chosen {
            Some(c) => c,
            None => device.default_output_config().map_err(|_| OPEN_NO_CONFIG)?,
        };
        let device_rate = supported.sample_rate();
        let sample_format = supported.sample_format();
        let config: cpal::StreamConfig = supported.config();
        let out_channels = config.channels as usize;

        let capacity = (rate as usize / 2).max(4096);
        let shared = Arc::new(Shared {
            ring: Mutex::new(Ring {
                buf: vec![0.0; capacity * CHANNELS],
                capacity,
                rd: 0,
                wr: 0,
                resample_pos: 0.0,
                playing: false,
            }),
            pos_frames: AtomicI64::new(0),
            pos_at: AtomicI64::new(0),
            queued: AtomicI64::new(0),
            gain: AtomicU32::new(1f32.to_bits()),
            failed: AtomicBool::new(false),
            device_rate,
            stream_rate: rate,
        });

        let cb_shared = shared.clone();
        let err_shared = shared.clone();
        let err_fn = move |error: cpal::Error| report_stream_error(&err_shared.failed, error.kind());

        let stream = match sample_format {
            SampleFormat::F32 => device.build_output_stream(
                config,
                move |data: &mut [f32], _| fill(&cb_shared, data, out_channels, |s, o| *o = s),
                err_fn,
                None,
            ),
            SampleFormat::I16 => device.build_output_stream(
                config,
                move |data: &mut [i16], _| {
                    fill(&cb_shared, data, out_channels, |s, o| *o = (s.clamp(-1.0, 1.0) * i16::MAX as f32) as i16)
                },
                err_fn,
                None,
            ),
            SampleFormat::U16 => device.build_output_stream(
                config,
                move |data: &mut [u16], _| {
                    let midpoint = u16::EQUILIBRIUM as f32;
                    fill(&cb_shared, data, out_channels, |s, o| *o = (s * midpoint + midpoint) as u16)
                },
                err_fn,
                None,
            ),
            _ => return Err(OPEN_NO_STREAM),
        }
        .map_err(|_| OPEN_NO_STREAM)?;
        Ok(Box::new(Output {
            shared,
            stream,
            device_started: Cell::new(false),
        }))
    }

    pub fn write(&self, samples: &[f32]) -> i32 {
        let frames = samples.len() / CHANNELS;
        let mut ring = self.shared.ring.lock().unwrap();
        let room = ring.capacity - (ring.wr - ring.rd) as usize;
        let n = frames.min(room);
        let cap = ring.capacity;
        for i in 0..n {
            let k = ((ring.wr as usize + i) % cap) * CHANNELS;
            ring.buf[k] = samples[i * CHANNELS];
            ring.buf[k + 1] = samples[i * CHANNELS + 1];
        }
        ring.wr += n as i64;
        self.shared.queued.fetch_add(n as i64, Ordering::Release);
        n as i32
    }

    pub fn room(&self) -> i32 {
        let ring = self.shared.ring.lock().unwrap();
        (ring.capacity - (ring.wr - ring.rd) as usize) as i32
    }

    pub fn queued(&self) -> i32 {
        self.shared.queued.load(Ordering::Acquire) as i32
    }

    pub fn position(&self) -> (i64, i64) {
        (
            self.shared.pos_frames.load(Ordering::Acquire),
            self.shared.pos_at.load(Ordering::Acquire),
        )
    }

    pub fn start(&self) {
        if self.failed() {
            return;
        }
        // Make the prebuffered frames available to the first callback from play().
        self.shared.ring.lock().unwrap().playing = true;
        if !self.device_started.get() {
            if self.stream.play().is_err() {
                self.shared.failed.store(true, Ordering::Release);
                return;
            }
            self.device_started.set(true);
        }
    }

    pub fn stop(&self) {
        self.shared.ring.lock().unwrap().playing = false;
        // ALSA hardware pause depends on the device and on the PCM having started.
        // Keep its worker running; it receives silence and cannot consume the ring.
        #[cfg(target_os = "macos")]
        if self.device_started.get() && !self.failed() {
            match self.stream.pause() {
                Ok(()) => self.device_started.set(false),
                Err(error) if error.kind() == ErrorKind::UnsupportedOperation => {}
                Err(_) => self.shared.failed.store(true, Ordering::Release),
            }
        }
    }

    pub fn flush(&self) {
        let mut ring = self.shared.ring.lock().unwrap();
        ring.rd = 0;
        ring.wr = 0;
        ring.resample_pos = 0.0;
        self.shared.pos_frames.store(0, Ordering::Release);
        self.shared.pos_at.store(0, Ordering::Release);
        self.shared.queued.store(0, Ordering::Release);
    }

    pub fn set_gain(&self, gain: f32) {
        self.shared.gain.store(gain.clamp(0.0, 4.0).to_bits(), Ordering::Release);
    }

    pub fn failed(&self) -> bool {
        self.shared.failed.load(Ordering::Acquire)
    }
}

/// The device callback: pulls stereo frames from the ring (with the gain), writes them spread across the device's
/// channels, pads the rest with silence, and publishes the audible position. When the device rate differs from the
/// stream rate, a linear resampler reads the ring at the ratio.
fn fill<T: Sample, F: Fn(f32, &mut T)>(shared: &Shared, data: &mut [T], out_channels: usize, put: F) {
    let Ok(mut ring) = shared.ring.try_lock() else {
        data.fill(T::EQUILIBRIUM);
        return;
    };
    if !ring.playing || shared.failed.load(Ordering::Acquire) {
        data.fill(T::EQUILIBRIUM);
        return;
    }
    let device_rate = shared.device_rate;
    let gain = f32::from_bits(shared.gain.load(Ordering::Acquire));
    let cap = ring.capacity;
    let consumed = if device_rate == shared.stream_rate {
        let mut consumed = 0;
        for frame in data.chunks_exact_mut(out_channels) {
            let (mut l, mut r) = (0.0, 0.0);
            if ring.rd < ring.wr {
                let k = (ring.rd as usize % cap) * CHANNELS;
                l = ring.buf[k] * gain;
                r = ring.buf[k + 1] * gain;
                ring.rd += 1;
                consumed += 1;
            }
            write_frame(&put, frame, l, r);
        }
        consumed
    } else {
        // Linear resample: step through the ring at stream_rate / device_rate per output frame.
        let step = shared.stream_rate as f64 / device_rate as f64;
        let available = (ring.wr - ring.rd) as f64;
        let mut pos = ring.resample_pos;
        for frame in data.chunks_exact_mut(out_channels) {
            let (mut l, mut r) = (0.0, 0.0);
            if pos < available {
                let i0 = ring.rd as usize + pos as usize;
                let frac = pos.fract() as f32;
                let k0 = (i0 % cap) * CHANNELS;
                // The final sample has no right neighbour. Hold it rather than leaving the ring stuck.
                let k1 = ((i0 + 1).min(ring.wr as usize - 1) % cap) * CHANNELS;
                l = (ring.buf[k0] * (1.0 - frac) + ring.buf[k1] * frac) * gain;
                r = (ring.buf[k0 + 1] * (1.0 - frac) + ring.buf[k1 + 1] * frac) * gain;
                pos += step;
            }
            write_frame(&put, frame, l, r);
        }
        // Count only queued frames. Preserve any overshoot so the next refill stays on the sampling grid.
        let consumed = pos.floor().min(available) as i64;
        ring.rd += consumed;
        ring.resample_pos = pos - consumed as f64;
        consumed
    };
    // Keep the published counts in the same flush epoch as the ring.
    shared.pos_frames.fetch_add(consumed, Ordering::Release);
    shared.pos_at.store(mono_ns(), Ordering::Release);
    shared.queued.fetch_sub(consumed, Ordering::Release);
}

#[inline]
fn write_frame<T, F: Fn(f32, &mut T)>(put: &F, frame: &mut [T], l: f32, r: f32) {
    // Front left / right carry the stereo; the device's other channels (centre, surrounds, LFE) get silence.
    for (ch, slot) in frame.iter_mut().enumerate() {
        let s = match ch {
            0 => l,
            1 => r,
            _ => 0.0,
        };
        put(s, slot);
    }
}

/// # Safety
/// `handle` comes from `wm_aout_open` and is released once.
pub unsafe fn close(handle: *mut c_void) {
    if handle.is_null() {
        return;
    }
    drop(Box::from_raw(handle as *mut Output));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_stream_failure_latches_output_loss() {
        let failed = AtomicBool::new(false);
        for kind in [ErrorKind::Xrun, ErrorKind::DeviceChanged, ErrorKind::RealtimeDenied] {
            report_stream_error(&failed, kind);
            assert!(!failed.load(Ordering::Acquire), "{kind:?}");
        }
        for kind in [ErrorKind::DeviceNotAvailable, ErrorKind::StreamInvalidated, ErrorKind::BackendError] {
            let failed = AtomicBool::new(false);
            report_stream_error(&failed, kind);
            report_stream_error(&failed, ErrorKind::Xrun);
            assert!(failed.load(Ordering::Acquire), "{kind:?}");
        }
    }

    // PipeWire's ALSA plugin lists 8-bit and 32-bit integer ranges before float ones: they must lose, not be taken first.
    #[test]
    fn config_rank_prefers_float_stereo_and_refuses_what_no_stream_writes() {
        assert_eq!(config_rank(SampleFormat::I8, 2), None);
        assert_eq!(config_rank(SampleFormat::I32, 2), None);
        assert!(config_rank(SampleFormat::F32, 2) < config_rank(SampleFormat::F32, 6));
        assert!(config_rank(SampleFormat::F32, 6) < config_rank(SampleFormat::I16, 2));
        assert!(config_rank(SampleFormat::I16, 2) < config_rank(SampleFormat::U16, 2));
    }

    #[test]
    fn resampling_drains_the_last_stereo_frame() {
        // A 48 kHz track played by a 44.1 kHz device must still reach end of stream.
        const TRACK_RATE: u32 = 48_000;
        const DEVICE_RATE: u32 = 44_100;
        const SAMPLE: f32 = 0.5;
        const QUEUED_FRAMES: usize = 1;
        const CALLBACK_FRAMES: usize = 2; // The second frame has no media left to play.
        let shared = Arc::new(Shared {
            ring: Mutex::new(Ring {
                buf: vec![SAMPLE; CHANNELS * QUEUED_FRAMES],
                capacity: QUEUED_FRAMES,
                rd: 0,
                wr: QUEUED_FRAMES as i64,
                resample_pos: 0.0,
                playing: false,
            }),
            pos_frames: AtomicI64::new(0),
            pos_at: AtomicI64::new(0),
            queued: AtomicI64::new(QUEUED_FRAMES as i64),
            gain: AtomicU32::new(1.0f32.to_bits()),
            failed: AtomicBool::new(false),
            device_rate: DEVICE_RATE,
            stream_rate: TRACK_RATE,
        });
        let mut samples = [SAMPLE; CHANNELS * CALLBACK_FRAMES];
        let render = |samples: &mut [f32]| fill(&shared, samples, CHANNELS, |sample, slot| *slot = sample);
        // The data callback must leave prebuffered frames in the ring until start.
        render(&mut samples);
        assert_eq!(samples, [0.0; CHANNELS * CALLBACK_FRAMES]);
        assert_eq!(shared.queued.load(Ordering::Acquire), QUEUED_FRAMES as i64);
        assert_eq!(shared.pos_frames.load(Ordering::Acquire), 0);
        shared.ring.lock().unwrap().playing = true;
        render(&mut samples);
        assert_eq!(samples[..CHANNELS], [SAMPLE; CHANNELS]);
        assert_eq!(samples[CHANNELS..], [0.0; CHANNELS]);
        assert_eq!(shared.queued.load(Ordering::Acquire), 0);
        assert_eq!(shared.pos_frames.load(Ordering::Acquire), QUEUED_FRAMES as i64);
    }

    #[test]
    fn resampling_keeps_its_sampling_grid_across_refills() {
        const FIRST_REFILL: usize = 2;
        const EXTRA_CHANNELS: usize = 1;
        const DEVICE_CHANNELS: usize = CHANNELS + EXTRA_CHANNELS;
        const SILENT_FRAME: [f32; DEVICE_CHANNELS] = [0.0; DEVICE_CHANNELS];
        // Repeat the value at the first split so holding the last queued sample matches interpolation.
        const TRACK: [[f32; CHANNELS]; 6] = [
            [0.125, -0.125],
            [0.25, -0.25],
            [0.25, -0.25],
            [0.5, -0.5],
            [0.75, -0.75],
            [1.0, -1.0],
        ];
        let capacity = TRACK.len();
        let start = capacity - 1; // The first two source frames straddle the ring wrap.

        for (stream_rate, device_rate, first_output_frames, small_refill, total_output_frames) in [
            (36_000, 48_000, 3, 0, 8), // Step 0.75: output at 0, 0.75, 1.5, then at 2.25 after refill.
            (84_000, 24_000, 1, 1, 2), // Step 3.5: skip the small refill and interpolate at 3.5.
        ] {
            // Both paths use the same samples. Only the write cursor controls when they become visible.
            let make_output = |available: usize| {
                let mut buf = vec![0.0; capacity * CHANNELS];
                for (offset, frame) in TRACK.iter().enumerate() {
                    let index = ((start + offset) % capacity) * CHANNELS;
                    buf[index..index + CHANNELS].copy_from_slice(frame);
                }
                Arc::new(Shared {
                    ring: Mutex::new(Ring {
                        buf,
                        capacity,
                        rd: start as i64,
                        wr: (start + available) as i64,
                        resample_pos: 0.0,
                        playing: true,
                    }),
                    pos_frames: AtomicI64::new(0),
                    pos_at: AtomicI64::new(0),
                    queued: AtomicI64::new(available as i64),
                    gain: AtomicU32::new(1.0f32.to_bits()),
                    failed: AtomicBool::new(false),
                    device_rate,
                    stream_rate,
                })
            };
            let render = |output: &Arc<Shared>, frames: usize| {
                // Start with nonzero samples so padding must overwrite every slot.
                let mut samples = vec![[1.0; DEVICE_CHANNELS]; frames];
                fill(output, samples.as_flattened_mut(), DEVICE_CHANNELS, |sample, slot| *slot = sample);
                samples
            };
            let refill = |output: &Arc<Shared>, frames: usize| {
                let mut ring = output.ring.lock().unwrap();
                ring.wr += frames as i64;
                output.queued.fetch_add(frames as i64, Ordering::Release);
            };
            let assert_drained = |output: &Arc<Shared>, consumed: usize| {
                let ring = output.ring.lock().unwrap();
                assert_eq!(ring.rd, ring.wr);
                assert_eq!(output.queued.load(Ordering::Acquire), 0);
                assert_eq!(output.pos_frames.load(Ordering::Acquire), consumed as i64);
            };

            let continuous = make_output(capacity);
            let expected = render(&continuous, total_output_frames + 1);
            assert_ne!(expected[total_output_frames - 1], SILENT_FRAME);
            assert_eq!(expected[total_output_frames], SILENT_FRAME);
            assert!(expected.iter().all(|frame| frame[CHANNELS] == 0.0));
            assert_drained(&continuous, capacity);

            let split = make_output(FIRST_REFILL);
            let first = render(&split, first_output_frames + 1);
            assert_eq!(first[..first_output_frames], expected[..first_output_frames]);
            assert_eq!(first[first_output_frames], SILENT_FRAME);
            assert_drained(&split, FIRST_REFILL);
            assert_eq!(render(&split, 1), [SILENT_FRAME]);
            assert_drained(&split, FIRST_REFILL);

            if small_refill != 0 {
                refill(&split, small_refill);
                assert_eq!(render(&split, 1), [SILENT_FRAME], "step skips the small refill");
                assert_drained(&split, FIRST_REFILL + small_refill);
            }
            refill(&split, capacity - FIRST_REFILL - small_refill);
            // Pausing after refill must preserve both the queued frames and the resampling grid.
            split.ring.lock().unwrap().playing = false;
            assert_eq!(render(&split, 1), [SILENT_FRAME]);
            assert_eq!(split.queued.load(Ordering::Acquire), (capacity - FIRST_REFILL - small_refill) as i64);
            split.ring.lock().unwrap().playing = true;
            assert_eq!(
                render(&split, total_output_frames - first_output_frames + 1),
                expected[first_output_frames..],
                "{stream_rate} Hz stream at {device_rate} Hz",
            );
            assert_drained(&split, capacity);
        }
    }
}
