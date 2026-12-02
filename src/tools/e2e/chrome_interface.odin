package e2e_scenarios

// The interface as a whole with no browser around it (chrome_world.odin): its own zoom, the developer tools docked at their size, the main menu over the window's edge and in a window lower than it, the themes, the history tree's text through a zoom, a row's menu over the downloads drop-down.

import "core:fmt"
import "core:math"
import "core:strings"
import "core:testing"
import "toolkit:draw"
import session "toolkit:testkit/session"
import "toolkit:platform"
import "toolkit:ui"
import "wb:browser"
import config "toolkit:config"
import "wb:page"

@(private = "file") ZOOM_SIZE :: [2]int{1000, 600}
@(private = "file") ZOOM_PREF :: "appearance.zoom"
@(private = "file") ZOOM_WITHIN :: 0.001
@(private = "file") ON_THE_TOOLBAR :: [2]f32{300, 10}                // window pixels, near the top of the window
@(private = "file") ON_THE_PAGE :: [2]f32{500, 400}
@(private = "file") WHEEL_UP :: [2]f32{0, -1}

@(private = "file")
zoom_of :: proc(w: ^Chrome_World) -> f64 { return config.float_of(&w.app.prefs, ZOOM_PREF) }

@(private = "file")
page_height :: proc(w: ^Chrome_World) -> f32 { return w.wnd.page_rect.max.y - w.wnd.page_rect.min.y }

@(test)
chrome_zoom_follows_the_keyboard_and_the_pointer :: proc(t: ^testing.T) {
	w := chrome_start(t, {size = ZOOM_SIZE})
	chrome_still(w)
	h0 := page_height(w)
	testing.expect(t, h0 > 0, "the chrome leaves the page an area")

	session.key(w.s, .Equal, {.Ctrl})
	testing.expect_value(t, zoom_of(w), 1)   // nothing of the interface has the keyboard: the key is the page's

	session.click(w.s, "address")
	session.key(w.s, .Equal, {.Ctrl}, repeat = 3)
	chrome_still(w)
	step := f64(ui.feel(w.wnd.ui).zoom_step)   // (what Ctrl+Plus multiplies the zoom by: chrome_zoom.odin)
	testing.expectf(t, abs(zoom_of(w) - step * step * step) < ZOOM_WITHIN, "the keys zoom the interface while it has the keyboard: %v", zoom_of(w))
	testing.expectf(t, page_height(w) < h0, "and it leaves the page less height: %v, was %v", page_height(w), h0)
	session.key(w.s, .N0, {.Ctrl})
	chrome_still(w)
	testing.expect_value(t, zoom_of(w), 1)
	testing.expect_value(t, page_height(w), h0)

	session.wheel(w.s, ON_THE_TOOLBAR, WHEEL_UP, {.Ctrl})
	chrome_still(w)
	testing.expectf(t, zoom_of(w) > 1, "Ctrl+wheel over the toolbar zooms it: %v", zoom_of(w))
	session.wheel(w.s, ON_THE_TOOLBAR, -WHEEL_UP, {.Ctrl})
	chrome_still(w)
	testing.expect_value(t, zoom_of(w), 1)

	session.wheel(w.s, ON_THE_PAGE, WHEEL_UP, {.Ctrl})
	chrome_still(w)
	testing.expect_value(t, zoom_of(w), 1)   // over the page: the page's
}

// Docked, the developer tools' panel has the size the handle of its view's zone gives it, and the page's area shrinks by the same amount, at the side and at the bottom. (The panel once
// ignored its size: it shared the room half and half with the page, whatever the splitter did.)
@(private = "file")
docked_panel_sizes :: proc(t: ^testing.T, dock: string, sizes: []int, along: int, loc := #caller_location) {
	SCALE :: f32(168.0 / 96)
	SIZE_WITHIN :: 4 * SCALE      // the handle's grab, a rounding
	w := chrome_start(t, {size = {1280, 800}, scale = SCALE, prefs = {"browser.devtools.visible=true", "browser.devtools.tab=console"}}, loc)
	// (where they sit is the view's memory, not a preference: placed as wren ctl places them)
	why := browser.control_devtools(w.app, "console", dock)
	testing.expectf(t, why == "", "docked at the %s: %s", dock, why, loc = loc)
	session.frames(w.s, 2)
	chrome_still(w, loc)
	room :: proc(w: ^Chrome_World, along: int) -> f32 { return w.wnd.page_rect.max[along] - w.wnd.page_rect.min[along] }
	panel :: proc(w: ^Chrome_World, along: int) -> f32 { r := w.wnd.own.devtools.rect; return r.max[along] - r.min[along] }
	// (the toolkit names each zone's handle by its edge: views_panels.odin)
	handle_name := fmt.tprintf("view_handle_%v", dock == "right" ? ui.View_Edge.Right : ui.View_Edge.Bottom)
	testing.expectf(t, panel(w, along) > 0, "the panel is docked at the %s", dock, loc = loc)
	whole := room(w, along) + panel(w, along)
	for size in sizes {
		handle := session.find(w.s, handle_name)
		testing.expectf(t, handle != nil, "the zone's handle %s", handle_name, loc = loc)
		if handle == nil { return }
		from := (handle.rect.min + handle.rect.max) * 0.5
		to := from
		to[along] -= f32(size) * SCALE - panel(w, along)   // (the handle is on the page's side: towards it, the panel grows)
		session.drag(w.s, from, to)
		chrome_still(w, loc)
		want := whole - f32(size) * SCALE
		testing.expectf(t, abs(panel(w, along) - f32(size) * SCALE) <= SIZE_WITHIN, "a panel of %d: it has %v, not %v", size, panel(w, along), f32(size) * SCALE, loc = loc)
		testing.expectf(t, abs(room(w, along) - want) <= SIZE_WITHIN, "a panel of %d: the page has %v, not %v", size, room(w, along), want, loc = loc)
	}
}

@(test)
chrome_docked_panel_has_its_size_at_the_side :: proc(t: ^testing.T) { docked_panel_sizes(t, "right", {220, 365, 160}, 0) }

@(test)
chrome_docked_panel_has_its_size_at_the_bottom :: proc(t: ^testing.T) { docked_panel_sizes(t, "bottom", {135, 210, 115}, 1) }

// The main menu that reaches the window's top edge: where it is drawn, the window answers the system's hit test (WM_NCHITTEST) with "client", not a resize band: the band's diagonal cursor
// showed over the menu, and the pointer's moves never reached it, so the lit row stayed where the pointer had been. Beside the menu, the band is still there. (The window procedure's
// own answer on a real window: real_window.odin.)
@(test)
chrome_open_menu_over_the_resize_band :: proc(t: ^testing.T) {
	// the tabs in a sidebar: the menu button is in the integrated title bar, near the window's right end
	SIZE :: [2]int{1280, 500}     // lower than the menu, which starts at the window's top
	IN_THE_TOP_BAND :: 2          // px
	FROM_THE_RIGHT_END :: 4       // px: the band's corner
	FROM_THE_RIGHT_IN_THE_MENU :: 100
	w := chrome_start(t, {size = SIZE, prefs = {"browser.tabs.position=left"}})
	chrome_still(w)
	width := f32(SIZE.x)
	corner := [2]f32{width - FROM_THE_RIGHT_END, IN_THE_TOP_BAND}
	band := [2]f32{width - FROM_THE_RIGHT_IN_THE_MENU, IN_THE_TOP_BAND}
	beside := [2]f32{width / 2, IN_THE_TOP_BAND}
	hit :: proc(w: ^Chrome_World, at: [2]f32) -> platform.Hit { return browser.control_hit_test(w.app, at) }

	testing.expect_value(t, hit(w, beside), platform.Hit.Top)          // no menu: the top band resizes
	testing.expect_value(t, hit(w, band), platform.Hit.Top)
	testing.expect_value(t, hit(w, corner), platform.Hit.Top_Right)    // its right end is the corner

	chrome_command(w, "browser.main_menu")
	session.frames(w.s, 2)
	testing.expect(t, ui.menu_any_open(), "the menu is open")
	chrome_still(w)
	// (the menu ends at its button's right end; the window's buttons beyond it keep the corner)
	menu, _, open := ui.menu_rect(0)
	testing.expect(t, open && menu.min.y <= IN_THE_TOP_BAND && menu.min.x < band.x && band.x < menu.max.x, "the menu reaches the top band, under the point tested")
	menu_end := [2]f32{menu.max.x - FROM_THE_RIGHT_END, IN_THE_TOP_BAND}
	testing.expect_value(t, hit(w, menu_end), platform.Hit.Client)     // the open menu over the band is the browser's, to its end
	testing.expect_value(t, hit(w, band), platform.Hit.Client)
	testing.expect_value(t, hit(w, beside), platform.Hit.Top)          // beside the menu the band still resizes
	testing.expect_value(t, hit(w, corner), platform.Hit.Top_Right)    // and the window's corner, past the menu, too
}

// The main menu in a window lower than it: as tall as the window, whole inside it, and scrolled; its rows are the toolkit's dense
// ones (the Feel's menu_item_em of the interface's em); End brings its last item into view, out of it at first.
@(test)
chrome_main_menu_scrolls_in_a_short_window :: proc(t: ^testing.T) {
	SIZE :: [2]int{1280, 500}
	w := chrome_start(t, {size = SIZE})
	chrome_still(w)
	chrome_command(w, "browser.main_menu")
	chrome_still(w)
	menu, sel, ok := ui.menu_rect(0)
	testing.expect(t, ok, "the menu is open")
	testing.expectf(t, menu.min.y == 0 && menu.max.y == f32(SIZE.y), "as tall as the window: %v", menu)
	row, _ := ui.menu_item_rect(0, sel)
	testing.expect_value(t, row.max.y - row.min.y, math.round(w.app.cfg.look.font_size * ui.feel(w.wnd.ui).menu_item_em))
	shown :: proc(menu: ui.Rect, idx: int) -> bool {
		r, ok := ui.menu_item_rect(0, idx)
		return ok && r.min.y >= menu.min.y && r.max.y <= menu.max.y
	}
	session.key(w.s, .End)
	chrome_still(w)
	_, last, _ := ui.menu_rect(0)
	testing.expect(t, last > sel, "End selects the last item")
	testing.expect(t, shown(menu, last) && !shown(menu, sel), "End scrolls the last item into view, the first out")
}

// Every theme of the interface paints the window from its own palette: in a real frame, on the offscreen renderer.
@(test)
chrome_themes_paint_from_their_palettes :: proc(t: ^testing.T) {
	Shown :: struct { name: string, mode: ui.Theme_Mode }
	THEMES := []Shown{{"Midnight", .Dark}, {"Midnight", .Light}, {"Graphite", .Dark}}
	BRIGHT :: 128 * 3   // the sum of a pixel's channels: above it, a light theme's
	w := chrome_start(t, {pixels = true})
	seen := make(map[[3]u8]string, len(THEMES), context.temp_allocator)
	for th in THEMES {
		_, _, known := ui.theme_find(ui.THEMES[:], th.name)
		testing.expectf(t, known, "a theme of the interface: %s", th.name)
		pal := ui.palette_of(th.name, th.mode == .Light)
		name := fmt.tprintf("%s %v", th.name, th.mode)
		delete(w.app.cfg.look.theme)
		w.app.cfg.look.theme = strings.clone(th.name)   // (what a change of appearance.theme and appearance.mode does)
		w.app.cfg.look.mode = th.mode
		session.frames(w.s, THEME_SETTLES)
		img := session.capture(w.s)
		c := session.pixel(img, img.width / 2, img.height - STATUS_BAR_INSIDE)
		colour := [3]u8{c.r, c.g, c.b}
		other, twice := seen[colour]
		testing.expectf(t, !twice, "%s draws as %s does: %v", name, other, colour)
		seen[colour] = name
		testing.expectf(t, (int(c.r) + int(c.g) + int(c.b) > BRIGHT) != pal.dark, "%s, its window's colour: %v", name, colour)
	}
}
@(private = "file") THEME_SETTLES :: 30      // frames: a palette's colours cross-fade
@(private = "file") STATUS_BAR_INSIDE :: 6   // px from the bottom: in the status bar, away from its text

// about:history's tree zoomed by its + key: frame by frame through the animation, the nodes' titles are drawn at the size the zoom gives them
// (the interface's em times the camera's zoom), growing with the nodes. They once kept a size of the 8 % steps text is laid out at, then jumped.
@(test)
chrome_history_tree_text_follows_the_zoom :: proc(t: ^testing.T) {
	ENTRIES :: 3
	SIZE_WITHIN :: 0.01   // of the size the zoom gives
	w := chrome_start(t, {pixels = true, prefs = {"appearance.animations=on"}, tabs = {"history"}})
	app := w.app
	app.tcfg = browser.tree_settings_from_prefs(&app.prefs)
	tab := w.wnd.tabs[0]
	tab.kind = .History
	for i in 0 ..< ENTRIES { page.session_push(&tab.session, fmt.tprintf("https://site%d.test/", i), 0) }
	app.hview.mode, app.hview.tree_tab = 1, tab.id
	defer browser.history_tree_destroy()
	defer page.session_destroy(&tab.session)
	chrome_still(w)
	testing.expect(t, app.tview.cam_ok && !app.tview.going, "the tree has its camera")
	marks := make([dynamic]draw.Text_Mark)
	defer delete(marks)
	app.dc.text_marks = &marks
	defer app.dc.text_marks = nil
	session.frame(w.s)
	z0 := app.tview.cam.zoom
	em := title_px(w, marks[:]) / z0
	testing.expect(t, em > 0, "the titles are drawn")

	session.event(w.s, {kind = .Key_Press, key = .Equal})
	session.event(w.s, {kind = .Key_Release, key = .Equal})
	clear(&marks)
	session.frame(w.s)
	testing.expect(t, app.tview.going, "+ zooms in, animated")
	prev := em * z0
	moving := 0
	for app.tview.going {
		clear(&marks)
		session.frame(w.s)
		want := em * app.tview.cam.zoom
		got := title_px(w, marks[:])
		testing.expectf(t, abs(got - want) <= want * SIZE_WITHIN, "frame %d: the titles at %v px, the zoom gives %v", w.s.frames, got, want)
		testing.expectf(t, got >= prev, "frame %d: the titles grow with the zoom: %v after %v", w.s.frames, got, prev)
		if got > prev { moving += 1 }
		prev = got
	}
	testing.expectf(t, app.tview.cam.zoom > z0 && moving > 1, "the zoom went from %v to %v, the titles grew in %d frames", z0, app.tview.cam.zoom, moving)
}

// The largest text the last frame drew in the history tree's canvas, out of its controls' bar: the nodes' titles.
@(private = "file")
title_px :: proc(w: ^Chrome_World, marks: []draw.Text_Mark) -> (px: f32) {
	view := w.app.tview.view_rect
	bar := draw.Rect{view.min + w.app.tview.controls.min, view.min + w.app.tview.controls.max}
	for m in marks {
		if m.glyphs <= 0 { continue }
		if !draw.rect_contains(view, m.pos) || draw.rect_contains(bar, m.pos) { continue }
		px = max(px, m.size)
	}
	return
}

@(private = "file") ROW_ID :: 1
@(private = "file") ROW_URL :: "https://files.test/report.pdf"
@(private = "file") ROW_NAME :: "report.pdf"
@(private = "file") ROW_BOX :: "dlr_1"   // the row of ROW_ID (dl_row)

// The toolbar's downloads drop-down: a right click on a row opens the row's menu over the drop-down, which stays open behind it (the menu once
// replaced the drop-down: a right click closed it). A press beside the row's menu, still on the drop-down, closes only the menu; Escape too.
@(test)
chrome_downloads_row_menu_over_the_panel :: proc(t: ^testing.T) {
	w := chrome_start(t)
	// a download of this session that failed: the button shows, its row has a menu
	d := new(browser.Download)
	d^ = {app = w.app, id = ROW_ID, url = strings.clone(ROW_URL), name = strings.clone(ROW_NAME), state = .Failed}
	append(&w.app.dls.list, d)
	testing.cleanup(t, proc(p: rawptr) { browser.downloads_shutdown((^browser.App)(p)) }, w.app)   // (before chrome_end)
	session.frames(w.s, 2)

	session.click(w.s, "downloads_icon")
	chrome_still(w)
	testing.expect_value(t, ui.menu_depth(), 1)
	row := session.get(w.s, ROW_BOX)
	session.click_at(w.s, session.center(row), .Right)
	chrome_still(w)
	testing.expect_value(t, ui.menu_depth(), 2)
	testing.expect(t, session.find_text(w.s, "Remove from the list") != nil, "the row's menu shows its items")

	// a press on the drop-down's title, beside the row's menu: the menu closes, the drop-down stays
	session.click_at(w.s, session.center(session.get(w.s, "dlp_title")))
	chrome_still(w)
	testing.expect_value(t, ui.menu_depth(), 1)

	// Escape closes the row's menu only
	session.click_at(w.s, session.center(row), .Right)
	chrome_still(w)
	testing.expect_value(t, ui.menu_depth(), 2)
	session.key(w.s, .Escape)
	chrome_still(w)
	testing.expect_value(t, ui.menu_depth(), 1)

	// an item does what it says and closes both
	session.click_at(w.s, session.center(row), .Right)
	chrome_still(w)
	session.click_text(w.s, "Remove from the list")
	chrome_still(w)
	testing.expect_value(t, len(w.app.dls.list), 0)
	testing.expect(t, !ui.menu_any_open(), "choosing closes the menu and the drop-down")
}
