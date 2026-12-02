# Third-party components

Wren's own code is under the PolyForm Strict License 1.0.0 ([LICENSE](LICENSE)). Its `gui_toolkit` is a separate project and stays MIT. `wren.exe` (`build\wren.exe`) statically links the
components below; their license texts are in the executable (bout:licenses) and in the repository.

| Component | Version | License | Where |
|---|---|---|---|
| [gui_toolkit](https://github.com/sachahjkl/gui_toolkit) | submodule `ext/gui_toolkit` | MIT | window, UI, renderer, text; see its `NOTICE.md` |
| [Direct3D 12 Agility SDK](https://devblogs.microsoft.com/directx/directx12agility/) (`D3D12Core.dll`, Microsoft) | 1.620.2 | Microsoft Software License Terms | Windows Direct3D 12 runtime, embedded compressed in `wren.exe` (extracted to the user's cache on first start); text in `about:licenses` |
| [Slug](https://github.com/EricLengyel/Slug) shaders and algorithm (Eric Lengyel), in gui_toolkit's `render/slug.bento` (compiled ahead of time to SPIR-V and DXIL) | commit `be3c13eb7d63f9e8aa5c583e42d92c374cb91d98` (`ext/gui_toolkit/src/font/slug_ref`) | MIT (also Apache-2.0); the patent is in the public domain since 2026-03-17 | optional text renderer (`text.renderer` = `slug`); credit required, text in `licenses\Slug-LICENSE-MIT.txt` |
| RAD Debugger icon font (`ui/icons.ttf` of gui_toolkit) | | MIT (Epic Games Tools) | toolkit icons |
| Roboto, Paper Mono (gui_toolkit embedded fonts) | | Apache-2.0, SIL OFL 1.1 | Roboto only when Segoe UI is missing; Paper Mono is the embedded monospace font |
| [Noto Color Emoji](https://github.com/googlefonts/noto-emoji) (COLR v1, Google) | Emoji 18, Google Fonts' build, commit `142c8963e7606b510c93a644c82a4c4cdeae6ef9` of `google/fonts`; the file without its OT-SVG table (`wrentool fetch emoji` pins both SHA-256) | SIL OFL 1.1 | the built-in emoji (unless `appearance.text.emoji_font` names another font): `build\emoji`, shipped as `emoji\NotoColorEmoji-COLRv1.ttf`; text in `licenses\NotoColorEmoji-OFL.txt` |
| [Unicode Character Database](https://www.unicode.org/Public/17.0.0/ucd/) (`UnicodeData.txt`, `DerivedGeneralCategory.txt`, `DerivedJoiningType.txt`, `DerivedBidiClass.txt`) | 17.0.0 | Unicode License v3 | the code points of the IDNA rules Lexbor leaves out (generated `src/shim/wb_idna_tables.h`: `wrentool gen idna`) |
| [Unicode emoji data](https://www.unicode.org/Public/18.0.0/ucd/emoji/emoji-data.txt) (`emoji-data.txt`) | 18.0.0 | Unicode License v3 | which characters are emoji (generated `font/emoji_data.odin` of gui_toolkit) |
| [Wasmtime](https://github.com/bytecodealliance/wasmtime) C API | 49.0.3 | Apache-2.0 WITH LLVM-exception | `build\wasmtime` (`wrentool fetch wasmtime`) |
| [Tracy](https://github.com/wolfpld/tracy) client | 0.14.1 | BSD-3-Clause | only the builds made with `WREN_TRACY=1` (`build\tracy`, `wrentool build tracy`), never shipped |
| [QuickJS-ng](https://github.com/quickjs-ng/quickjs) | 0.17.0, patched (`native/js/patches`) | MIT | the JavaScript engine, compiled to WebAssembly (`src\tools\buildjs`) and embedded |
| [emmalloc](https://github.com/emscripten-core/emscripten), through Odin's `base:runtime` (`wasm_allocator`) | | MIT / NCSA (Emscripten) | the heap of the JavaScript module |
| [webref](https://github.com/w3c/webref) `@webref/idl` | 3.85.2 (`native/js/webref/VERSION`) | MIT | the Web IDL the JavaScript bindings are generated from (`native/js/odin/bindings_gen.odin`) |
| [Lexbor](https://github.com/lexbor/lexbor) | 3.0.1 | Apache-2.0 | submodule `ext/lexbor`; `lexbor/url/url.c` is compiled with two changes where it differs from the URL Standard (`LEXBOR_PATCHES` in `src/tools/wrentool/deps/lexbor.odin`: a last label of digits past 2^32 then letters, a dot segment ended by `?` or `#`) |
| [Public Suffix List](https://publicsuffix.org) | `src/url/public_suffix_list.dat` | MPL-2.0 | embedded |
| [resvg / usvg / tiny-skia](https://github.com/linebender/resvg) | 0.48.1 | Apache-2.0 OR MIT (tiny-skia: BSD-3-Clause) | `native/media` |
| [image-webp](https://github.com/image-rs/image-webp) | 0.2.4 | MIT OR Apache-2.0 | `native/media` |
| [image](https://github.com/image-rs/image) (PNG, JPEG, GIF, BMP, ICO, TIFF; png, zune-jpeg, gif, tiff, moxcms) | 0.25.10 | MIT OR Apache-2.0 | `native/media` |
| [zenavif-parse](https://crates.io/crates/zenavif-parse) | 0.6.2 | MPL-2.0 | `native/media` |
| [rav1d](https://github.com/memorysafety/rav1d) | 1.1.0 | BSD-2-Clause | `native/media` |
| [vp9dec](https://github.com/ChanyaVRC/vp9dec) | 0.1.1 | MIT | `native/media` (software VP9) |
| [qcms](https://github.com/FirefoxGraphics/qcms) | 0.3.0 | MIT | `native/media` |
| [brotli-decompressor](https://github.com/dropbox/rust-brotli-decompressor) | 6.1.0 | BSD-3-Clause OR MIT | `native/media` |
| [Symphonia](https://github.com/pdeljanov/Symphonia) (AAC-LC, MP3, FLAC, Vorbis, PCM audio decoding) | 0.5.4 | MPL-2.0 | `native/media` (Linux / macOS audio) |
| [opus](https://github.com/SpaceManiac/opus-rs) (bindings to Xiph's [libopus](https://opus-codec.org), built from source by `cc`) | 0.3.0 (libopus 1.x) | MIT (libopus: BSD-3-Clause) | `native/media` (Opus audio) |
| [cpal](https://github.com/RustAudio/cpal) (audio output: ALSA on Linux, served by PipeWire / PulseAudio) | 0.15.3 | Apache-2.0 | `native/media` (Linux / macOS audio output) |
| [openh264](https://github.com/cisco/openh264) (Cisco's H.264 decoder, downloaded at run time, `dlopen`ed; never built from source — the patent licence covers only Cisco's own binaries) | binary release pinned by `wrentool fetch openh264` | BSD-2-Clause | optional, loaded at run time on Linux (`media.h264.backend`) |
| [libfido2](https://github.com/Yubico/libfido2) (Yubico's CTAP2 library, the system's own; `dlopen`ed, never bundled) | the distribution's | BSD-2-Clause | optional, loaded at run time on Linux (Web Authentication security keys) |
| [libva / libva-drm](https://github.com/intel/libva) (VA-API, the GPU's video decoder; `dlopen`ed, never bundled) | the distribution's | MIT | optional, loaded at run time on Linux (`media.h264.backend` = `vaapi`) |
| [tokio](https://github.com/tokio-rs/tokio), [hyper](https://github.com/hyperium/hyper), [hyper-util](https://github.com/hyperium/hyper-util), [h2](https://github.com/hyperium/h2), [h3 / h3-quinn](https://github.com/hyperium/h3) | 1.54.1, 1.12.0, 0.1.21, 0.4.20, 0.0.8 / 0.0.10 | MIT | `native/net` (the built-in network stack) |
| [quinn](https://github.com/quinn-rs/quinn) (QUIC), [tungstenite / tokio-tungstenite](https://github.com/snapview/tungstenite-rs) (WebSocket) | 0.11.12, 0.30.0 | MIT OR Apache-2.0 (tokio-tungstenite: MIT) | `native/net` |
| [rustls](https://github.com/rustls/rustls), [rustls-platform-verifier](https://github.com/rustls/rustls-platform-verifier), [tokio-rustls](https://github.com/rustls/tokio-rustls) | 0.23.46, 0.6.2, 0.26.6 | Apache-2.0 OR ISC OR MIT (the verifier and tokio-rustls: MIT OR Apache-2.0) | `native/net` (TLS) |
| [ring](https://github.com/briansmith/ring), [rustls-webpki](https://github.com/rustls/webpki), [untrusted](https://github.com/briansmith/untrusted) | 0.17.14, 0.103.16, 0.9.0 | Apache-2.0 AND ISC (webpki, untrusted: ISC) | `native/net` (cryptography, certificate parsing) |
| [wgpu](https://github.com/gfx-rs/wgpu), [naga](https://github.com/gfx-rs/wgpu/tree/trunk/naga), [pp-rs](https://github.com/Kangz/glslpp-rs) (WebGL: the device, the shader translator) | 30.0.1, 0.2.1 | MIT OR Apache-2.0; pp-rs BSD-3-Clause | `native/webgl` |
| [p521](https://github.com/RustCrypto/elliptic-curves) (RustCrypto: P-521 for `crypto.subtle`, with `ecdsa` and `elliptic-curve`) | 0.14.0 | Apache-2.0 OR MIT | `native/crypto` |
| other Rust crates (with those of the toolkit's text backend and accessibility adapter) | `native/Cargo.lock` | MIT, Apache-2.0, BSD, Zlib, Unicode-3.0… | `native/rust-crates.txt` (also in `about:licenses`) lists each one |

The license texts of QuickJS-ng, emmalloc, and webref are kept in
[`native/js/licenses`](native/js/licenses).

Build-time only (not shipped): [Odin](https://github.com/odin-lang/Odin) (BSD-3-Clause), [NASM](https://www.nasm.us) 2.16.03 (BSD-2-Clause), MSVC, Rust, Go.

Tests only (fetched at a pinned commit into `build\`, not shipped): [test262](https://github.com/tc39/test262)
(BSD-3-Clause) and [web-platform-tests](https://github.com/web-platform-tests/wpt) (BSD-3-Clause); `wpt/` holds the
list of folders Wren runs, their manifest and Wren's expectations.

Test and demo data: the fonts of `examples/site/fonts` and `native/media/tests/fonts` keep their licenses next to them
(Roboto: Apache-2.0; Fira Code, Noto Sans JP: SIL OFL 1.1; Twemoji graphics: CC-BY 4.0; color font test files:
Apache-2.0 / OFL, see each `*-LICENSE*.txt`).
