package browser

import "core:strings"
import "core:testing"
import "toolkit:render"

@(test)
start_error_formats_renderer_failure_and_skips_box_with_stderr :: proc(t: ^testing.T) {
	test_app(t)
	r: render.Renderer
	testing.expect_value(t, render_init_error_text(&r, "renderer init failed"), "renderer init failed")

	detail := "AMD Radeon(TM) Graphics: shader model 6.5 (needs 6.9)"
	r.failure.error = .Shader_Model
	r.failure.detail_len = copy(r.failure.detail[:], detail)
	why := render_init_error_text(&r, "renderer init failed")
	testing.expectf(t, strings.contains(why, detail), "renderer failure carries driver detail: %q", why)
	testing.expectf(t, strings.contains(why, "too old"), "renderer failure states why shaders failed: %q", why)

	line := start_error_line(why)
	testing.expectf(t, strings.has_prefix(line, APP_NAME + ": ") && strings.contains(line, detail), "stderr line prefixes APP_NAME: %q", line)

	// Under a test runner stderr is attached, so start_error_box returns immediately without opening a modal dialog.
	testing.expect(t, start_error_has_stderr(), "test runner has stderr attached")
	start_error_box(APP_NAME, why)
}
