type: Fixed

**OffscreenCanvas in Web Workers.** Keep `OffscreenCanvas` contexts created inside Web Workers on the software rasterizer instead of accessing the main thread's GPU renderer concurrently, fixing intermittent `convertToBlob()` failures and cross-thread renderer races.
