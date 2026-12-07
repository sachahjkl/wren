type: Added

**Zstandard HTTP response decoding.** HTTP requests now advertise `zstd` in `Accept-Encoding`, and responses with `Content-Encoding: zstd` are decoded transparently using Formula's `std:compress/zstd` under the configured response size limit.
