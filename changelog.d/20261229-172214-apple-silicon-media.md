type: Added

**Media playback on Apple Silicon.** Wren uses its built-in AV1, VP9 and audio decoders with CoreAudio output.
If the device is unavailable or silence is selected, playback keeps time without sound.
H.264 and HEVC are unavailable on macOS.
The built-in decoder reports AAC support only for AAC-LC when a source names the AAC profile.
