#+build !windows
package browser

start_error_has_stderr :: proc() -> bool { return true }

start_error_box :: proc(title, why: string) {}
