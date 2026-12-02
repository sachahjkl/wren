#+build windows
package browser

@(require) import "core:os"
@(require) import "core:strings"
@(require) import win "core:sys/windows"

// Tests that copy wren.exe into a throwaway folder (policy, wren.com, Setup install/uninstall, portable, single-instance)
// cannot place d3d10warp.dll beside the copy without changing what the folder holds (Setup's uninstall checks every file
// in its install folder). Preloading the test WARP 1.0.22 DLL into the process's module table makes DXGI's later
// LoadLibrary("d3d10warp.dll") reuse it before falling through to System32's older WARP. Never compiled into release builds.
preload_test_warp_dll :: proc() {
	when IS_DEV_BUILD {
		path, ok := os.lookup_env("WREN_TEST_WARP_DLL", context.temp_allocator)
		if !ok || path == "" { return }
		norm, _ := strings.replace_all(path, "/", "\\", context.temp_allocator)
		_ = win.LoadLibraryW(win.utf8_to_wstring(norm, context.temp_allocator))
	}
}
