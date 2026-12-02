package browser

import "core:fmt"
import "core:log"
import "toolkit:render"

// Formats the user-facing startup failure message for a failed renderer init, falling back to `fallback` when the
// renderer recorded no specific failure text.
render_init_error_text :: proc(r: ^render.Renderer, fallback: string, allocator := context.temp_allocator) -> string {
	why := render.init_failure_text(r, allocator)
	return why != "" ? why : fallback
}

// Formats the standard-error line written on startup failure.
start_error_line :: proc(why: string, allocator := context.temp_allocator) -> string {
	return fmt.aprintf("%s: %s", APP_NAME, why, allocator = allocator)
}

// Logs a startup failure, writes "<APP_NAME>: <why>" to stderr, and on Windows shows a native error dialog when
// `!headless` and standard error is not attached (double-clicking wren.exe).
start_error_report :: proc(why: string, headless: bool) {
	log.error(why)
	fmt.eprintln(start_error_line(why))
	if !headless { start_error_box(APP_NAME, why) }
}
