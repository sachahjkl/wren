# Connect media playback to Web Audio

The device output remains the media clock. Its queue, stereo mix and start thresholds still drive picture timing.
Copy decoded channels before the speaker mix, but admit only frames the output accepted. Use the same trim,
overlap, gap and playback-rate decisions for both paths.

The graph and player share a bounded PCM ring with independent references. A decoder worker publishes samples outside
the player lock. The graph takes the ring lock only if it is free and renders silence on contention. It never follows
a player, graph or node identifier from a decoder worker. A recycled node cannot receive samples from its predecessor.

Read the page's current audio output preference when an AudioContext starts or resumes.
When the profile changes the preference, publish it to the graphs of its live pages.
Each graph owns an atomic copy. The render worker reads that copy at each device open, including after device loss.
It does not borrow the page or the profile. A preference change does not interrupt an open stream.
The environment override and the fallback to clocked silence apply to both media elements and Web Audio.

Web Audio asks the current profile once more per run if the failed device consumed queued frames.
A start request alone does not prove playback. If the device never consumed frames or the replacement fails,
keep rendering on clocked silence until the context resumes. Keep the graph frame counter across output changes.

CPAL 0.18.2 reports ALSA write failures to its worker loop, where stream drop can stop the next iteration.
An underrun or overload does not mark the output as lost. ALSA prepares the PCM again after an underrun.
CoreAudio's default audio unit keeps its stream format across an automatic reroute.
CPAL reports device loss if no default device remains. A refused real-time priority request also leaves the stream usable.
Report device loss, an invalidated configuration or another backend failure through the existing output failure flag.

One second without consumption allows for startup and several callback periods.
An empty queue disarms the deadline unless a write is blocked. Suspend closes the output; resume starts a fresh deadline.
The render worker abandons the old queue and any unwritten samples from the failed output.

CPAL builds both streams stopped. Start them only after the caller has had a chance to prebuffer.
On Linux, pause consumption in software. This also works when ALSA cannot pause or has not yet started the PCM.
The device can finish audio already submitted, then receives silence until resume.
On macOS, also ask CoreAudio to stop the audio unit while paused.
Stream control and destruction run on the audio owner thread.
The callback emits silence on ring lock contention without advancing the media clock.
Flush resets the ring, the resampler and the published position together. CPAL cannot retract audio already sent to the device.

The tab's speaker uses the last block accepted by a real output as an estimate.
Wait for the first consumed frames. Clear the speaker on loss, mute, clocked silence or shutdown.

The graph and player use one progress deadline. Pending frames or a refused write arm it while playback is expected.
Keep the last confirmed consumed count when a measurement is unavailable. A missing measurement alone does not reset
the deadline or erase evidence for one replacement attempt. An output that never played goes directly to clocked silence.

WASAPI measures the device clock and the render padding before the next submission. Padding plus the submission
history distinguishes source frames from underrun silence, even when the device clock stops reporting.
Publish only confirmed source frames and keep their count monotone until a flush.

On Windows, the WASAPI worker owns COM initialization, device interfaces and their release.
The caller waits for the open result before it publishes the output to the graph or player.
Release the interfaces before leaving COM, including when setup fails partway.

Prebuffer during pause so the first frames are ready when the audio worker starts the output. Keep the read cursor
still while paused.
Apply element volume and mute when the graph reads, so buffered frames obey a new setting. Tab mute still acts on the
graph destination. An epoch discards buffered data on seek, output replacement, end and teardown. A late decoder
publication cannot make the discarded data playable. Keep the decoder's channel count and order within the graph limit.

The ring covers the output's usual half-second queue and has a fixed frame ceiling for high-rate sources. A full ring
discards its oldest frames. Web Audio renders at its own rate and can suspend independently of the media clock.
An epoch does not retract a quantum that the graph has already processed or the destination has already queued.

Opus pre-skip and seek lead-in go through the decoder and player trim before the capture sees PCM.
The capture keeps all decoded speakers in the same order as the stereo mix input.
