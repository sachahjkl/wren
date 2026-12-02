#+build linux
package test_all

import "core:fmt"
import "core:os"
import "core:strings"

// What the steps of Linux run has no window: no desktop of its own.
on_own_desktop :: proc(code: ^int) -> bool { return false }

process_stacks_text :: proc(pid: int) -> string { return fmt.tprintfln("process %d: no stacks on this system", pid) }

warn_programs_running :: proc() {}

fetch_emoji_when_missing :: proc() {}

fetch_d3d12_when_missing :: proc() {}

copy_d3d12_test_dlls :: proc(dest: string) {}

// Package js_image #loads build/js/wren_js.wasm, which ./build.sh deps makes (buildjs): an empty file lets odin check go through, and the tests that run the JS engine (page, blocker) are skipped while it
// is a stub. Package browser #loads the third-party licence texts bundled into the executable: the build fetches them with ./build.sh deps, empty stubs let the check go through when they are absent. True: the engine is a stub.
linux_prepare_stubs :: proc() -> (js_stub: bool) {
	_ = os.make_directory_all("build/linux")
	_ = os.make_directory_all("build/js")
	fi, err := os.stat("build/js/wren_js.wasm", context.temp_allocator)
	if err != nil || fi.size == 0 {
		_ = os.write_entire_file("build/js/wren_js.wasm", "")
		js_stub = true
	}
	for f in ([]string{"build/wasmtime/LICENSE", "ext/lexbor/LICENSE", "ext/lexbor/NOTICE"}) {
		if os.exists(f) { continue }
		_ = os.make_directory_all(f[:strings.last_index_byte(f, '/')])
		_ = os.write_entire_file(f, "")
	}
	return
}
