#+build !windows
package deps

import "core:fmt"
import "core:os"
import "wb:tools/tooling"

// Wasmtime is built from source inside native/wasmtime_capi (linked into build/native-linux/libwren_native.a);
// this step only copies its license file where src/browser/third_party.odin embeds it.
fetch_wasmtime :: proc(o: Options) -> bool {
	dest := "build/wasmtime/LICENSE"
	if !o.force && os.exists(dest) {
		tooling.say(o.log, fmt.tprintfln("wasmtime %s license already in %s", WASMTIME_VERSION, dest))
		return true
	}
	_ = os.make_directory_all("build/wasmtime")
	if os.copy_file(dest, "native/wasmtime_capi/LICENSE") != nil { return fail(o, "the Wasmtime license cannot be copied from native/wasmtime_capi/LICENSE") }
	tooling.say(o.log, fmt.tprintfln("wasmtime %s license copied to %s (runtime built into libwren_native.a)", WASMTIME_VERSION, dest))
	return true
}

fetch_openh264 :: proc(o: Options) -> bool {
	out := "build/openh264-linux"
	so := fmt.tprintf("%s/%s", out, OPENH264_SONAME)
	stamp := fmt.tprintf("%s/VERSION", out)
	if !o.force && os.exists(so) && read_stamp(stamp) == OPENH264_VERSION {
		tooling.say(o.log, fmt.tprintfln("openh264 %s already in %s", OPENH264_VERSION, out))
		return true
	}
	asset := fmt.tprintf("libopenh264-%s-%s.7.so.bz2", OPENH264_VERSION, OPENH264_ARCH)
	if len(OPENH264_SHA256) == 0 { return fail(o, fmt.tprintf("set the SHA-256 of %s in src/tools/wrentool/deps/fetch.odin before fetching", asset)) }
	file := fmt.tprintf("%s/%s", TEMP_DIR, asset)
	if !tooling.download_pinned(fmt.tprintf("%s/%s", OPENH264_URL, asset), file, OPENH264_SHA256, o.log) { return false }
	_ = os.make_directory_all(out)
	if tooling.run({command = {"sh", "-c", fmt.tprintf(`bunzip2 -c '%s' > '%s' && chmod 0644 '%s' && ln -sf %s '%s/libopenh264.so'`, file, so, so, OPENH264_SONAME, out)}, log = o.log}) != 0 { return fail(o, "the OpenH264 file cannot be unpacked") }
	tooling.say(o.log, fmt.tprintfln("openh264 %s in %s (set media.h264.openh264_path to %s, or add %s to the library path)", OPENH264_VERSION, out, so, out))
	return write_stamp(stamp, OPENH264_VERSION)
}
