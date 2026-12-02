#+build windows
package browser

import win "core:sys/windows"

// A program built with -subsystem:windows has no standard error: what start_error_report wrote there is lost, so the
// person gets a message box. A program with a console (a terminal, a test runner, CI) has read the line: no box, which
// would otherwise block until someone closes it.
start_error_has_stderr :: proc() -> bool {
	err := win.GetStdHandle(win.STD_ERROR_HANDLE)
	return err != nil && err != win.INVALID_HANDLE_VALUE
}

start_error_box :: proc(title, why: string) {
	if start_error_has_stderr() { return }
	win.MessageBoxW(nil, win.utf8_to_wstring(why, context.temp_allocator), win.utf8_to_wstring(title, context.temp_allocator), win.MB_OK | win.MB_ICONERROR)
}
