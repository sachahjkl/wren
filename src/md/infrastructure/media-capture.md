# Connect media playback to Web Audio

The device output remains the media clock. Its queue, stereo mix and start thresholds still drive picture timing.
Copy decoded channels before the speaker mix, but admit only frames the output accepted. Use the same trim,
overlap, gap and playback-rate decisions for both paths.

The graph and player share a bounded PCM ring with independent references. A decoder worker publishes samples outside
the player lock. The graph takes the ring lock only if it is free and renders silence on contention. It never follows
a player, graph or node identifier from a decoder worker. A recycled node cannot receive samples from its predecessor.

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
