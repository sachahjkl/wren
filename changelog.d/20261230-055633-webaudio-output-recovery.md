type: Fixed

**Keep Web Audio running when an output fails.** On macOS, the audio graph recovers if the default device stops consuming audio. Clocked silence keeps the graph running if no device takes over. Silence does not light the tab's speaker. On Linux, a failed audio write no longer traps the output worker during close. Playback can recover from a temporary underrun on Linux and an audio overload on macOS.
