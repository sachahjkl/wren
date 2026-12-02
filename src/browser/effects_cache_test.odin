package browser

import "core:log"
import "core:sync"
import "core:testing"
import "toolkit:draw"
import "toolkit:font"
import "toolkit:render"
import config "toolkit:config"
import "wb:dom"
import "wb:html"
import lay "wb:layout"
import "wb:style"

// Kept effect results (effects_cache.odin) against direct drawing, on an offscreen renderer (WARP): filtered groups,
// a drop shadow, a blend mode, a backdrop and a blurred text shadow composited from their kept results give the
// pixels of drawing them; a scroll reuses them (moved); a changed color under a backdrop or inside a filtered group
// draws them again.

@(private = "file")
Fx_Cx :: struct {
	r:     render.Renderer,
	fonts: font.State,
	face:  font.Font_Id,
	dc:    draw.Context,
	doc:   ^dom.Document,
	eng:   ^style.Engine,
	st:    ^style.Styled,
	l:     Layout,
	prefs: config.Prefs,
}

@(private = "file") FX_SIZE :: [2]int{360, 300}

@(private = "file")
fx_font :: proc(user: rawptr, families: []string, weight: u16, italic: bool) -> lay.Font { return lay.Font((^Fx_Cx)(user).face) }
@(private = "file")
fx_width :: proc(user: rawptr, f: lay.Font, size: f32, text: string) -> f32 { return font.text_width(&(^Fx_Cx)(user).fonts, font.Font_Id(f), size, text) }
@(private = "file")
fx_metrics :: proc(user: rawptr, f: lay.Font, size: f32) -> lay.Font_Metrics { return {ascent = 0.8 * size, descent = 0.2 * size, x_height = 0.5 * size} }

@(private = "file")
fx_open :: proc(f: ^Fx_Cx, src: string) -> bool {
	f.prefs = config.prefs_make()
	register_all_prefs(&f.prefs)
	s := render_settings_from_prefs(&f.prefs)
	if !render.init_offscreen(&f.r, FX_SIZE, software = true, space = s.space) { return false }
	render.set_text_rendering(&f.r, s.text)
	font.init(&f.fonts)
	ok: bool
	f.face, ok = font.load_embedded(&f.fonts, font.FALLBACK_UI_DATA)
	draw.init(&f.dc, &f.r, &f.fonts)
	the_app.page_render.settings = lay.settings_from_prefs(&f.prefs)
	the_app.effects_settings = effects_settings_from_prefs(&f.prefs)
	the_app.fx_settings = fx_settings_from_prefs(&f.prefs)
	render.set_filter_precision(&f.r, the_app.fx_settings.precision)
	the_app.compositor_settings = compositor_settings_from_prefs(&f.prefs)
	the_app.compositor_settings.chunk_items = 8
	the_app.compositor_settings.settle_ms = 0
	f.doc = dom.document_create(nil)
	html.parse_into(f.doc, f.doc.root, transmute([]byte)src, 2_000_000)
	ss := style.settings_default()
	f.eng = style.engine_make(ss)
	style.settings_destroy(&ss)
	style.sync_document_sheets(f.eng, f.doc, "about:test")
	f.st = style.compute_styles(f.eng, f.doc, {})
	lay.run(&f.l, lay.Input{doc = f.doc, styled = f.st, settings = &the_app.page_render.settings,
		text = lay.Text_Api{user = f, font = fx_font, width = fx_width, metrics = fx_metrics},
		viewport = {f32(FX_SIZE.x), f32(FX_SIZE.y)}, scale = 1, band_h = 256})
	return ok
}

@(private = "file")
fx_close :: proc(f: ^Fx_Cx) {
	layout_destroy(&f.l)
	style.styled_destroy(f.st)
	style.engine_destroy(f.eng)
	dom.document_destroy(f.doc)
	draw.destroy(&f.dc)
	render.destroy(&f.r)
	font.destroy(&f.fonts)
	config.prefs_destroy(&f.prefs)
}

@(private = "file")
fx_paint :: proc(f: ^Fx_Cx, composited: bool, scroll: f32 = 0) -> []u8 {
	the_app.compositor_settings.enabled = composited
	size := draw.Vec2{f32(FX_SIZE.x), f32(FX_SIZE.y)}
	draw.begin_frame(&f.dc, size)
	render.frame_begin(&f.r, {1, 1, 1, 1})
	paint(&f.l, &f.dc, f.doc, {0, 0}, size, scroll, {{0, 0}, size})
	draw.end_frame(&f.dc)
	render.frame_end(&f.r)
	return render.read_pixels(&f.r, context.temp_allocator)
}

// Composited (frames enough for the results to be kept), then direct: the same pixels; the stats of the last
// composited frame.
@(private = "file")
fx_same :: proc(t: ^testing.T, f: ^Fx_Cx, what: string, scroll: f32 = 0, frames := 3, loc := #caller_location) -> draw.Layer_Cache_Stats {
	a: []u8
	for _ in 0 ..< frames { a = fx_paint(f, true, scroll) }
	s := draw.layer_cache_stats(&f.dc)
	b := fx_paint(f, false, scroll)
	worst, count := 0, 0
	for i in 0 ..< len(a) {
		d := abs(int(a[i]) - int(b[i]))
		worst = max(worst, d)
		if d > 0 { count += 1 }
	}
	log.infof("%s: %d of %d bytes differ, worst %d; %v", what, count, len(a), worst, s)
	testing.expectf(t, worst <= 2, "%s: composited with kept effects differs from direct drawing (%d bytes, worst %d; %v)", what, count, worst, s, loc = loc)
	return s
}

FX_CACHE_PAGE :: `<!doctype html><html><head><style>
html, body { margin: 0; background: #fff; font-size: 13px }
.bg { position: relative; height: 220px; background: linear-gradient(90deg, #ff8787, #ffd43b 50%, #4dabf7) }
.stripe { position: absolute; left: 0; width: 360px; height: 6px; background: rgba(0, 0, 0, 0.4) }
.card { position: absolute; left: 20px; top: 20px; width: 100px; height: 60px; background: #69db7c; border-radius: 8px;
        filter: drop-shadow(3px 4px 3px rgba(0, 0, 0, 0.5)) sepia(0.6) }
.blurred { position: absolute; left: 150px; top: 20px; width: 80px; height: 60px; background: #7048e8; filter: blur(5px) }
.glass { position: absolute; left: 60px; top: 110px; width: 160px; height: 70px; border-radius: 12px;
         backdrop-filter: blur(8px) saturate(1.5); background: rgba(255, 255, 255, 0.2) }
.mult { position: absolute; left: 250px; top: 110px; width: 80px; height: 60px; background: #e64980; mix-blend-mode: multiply }
.glow { margin: 6px; font-size: 20px; text-shadow: 0 0 6px #1971c2 }
.long { height: 600px }
</style></head><body><div class="bg"><div class="stripe" style="top: 40px"></div><div class="stripe" style="top: 140px"></div>
<div class="card" id="card">card</div><div class="blurred"></div><div class="glass" id="glass">glass</div><div class="mult"></div></div>
<p class="glow">Glowing text</p><div class="long"></div></body></html>`

@(test)
kept_effects_match_direct_drawing :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)   // the compositor's state (compositor_test.odin)
	defer sync.mutex_unlock(&compositor_test_lock)
	page_render_test_lock()
	defer page_render_test_unlock()
	f := new(Fx_Cx)
	defer free(f)
	if !fx_open(f, FX_CACHE_PAGE) { testing.fail_now(t, "no D3D11 device (WARP) or font") }
	defer fx_close(f)
	fx_paint(f, false)   // the glyph atlas fills in the same order for both
	s := fx_same(t, f, "kept effects")
	testing.expectf(t, s.hits >= 4 && s.misses == 0, "every effect reused on the third frame: %v", s)

	// the document scrolls by whole pixels: the kept results move with it
	s = fx_same(t, f, "scrolled", 31, 1)
	testing.expectf(t, s.hits >= 4 && s.misses == 0, "scrolling reuses them: %v", s)

	// a color inside a filtered group: that group is filtered again, the others are reused
	card := dom.find_by_id(f.doc, "card")
	for &it in f.l.items {
		if it.node != card || it.kind != .Box { continue }
		nc := new(style.Computed, context.temp_allocator)
		nc^ = it.cs^
		nc.background_color = {0.9, 0.2, 0.1, 1}
		it.cs = nc
	}
	f.l.restyled += 1
	f.l.passes[.Refresh] += 1
	s = fx_same(t, f, "a color in a filtered group", 31, 1)
	testing.expectf(t, s.misses >= 1 && s.hits >= 3, "the changed group is drawn again, the others reused: %v", s)

	// the stripe under the glass changes color: its backdrop is captured again
	for &it in f.l.items {
		if it.kind != .Box || it.cs == nil || it.cs.background_color.a != 0.4 { continue }
		nc := new(style.Computed, context.temp_allocator)
		nc^ = it.cs^
		nc.background_color = {0, 0.3, 0, 0.6}
		it.cs = nc
	}
	f.l.restyled += 1
	f.l.passes[.Refresh] += 1
	s = fx_same(t, f, "under the glass changed", 31, 1)
	testing.expectf(t, s.misses >= 1, "the backdrop is captured again: %v", s)
	fx_same(t, f, "settled again", 0)

	// caching off: the same pixels
	the_app.fx_settings.enabled = false
	defer the_app.fx_settings.enabled = true
	s = fx_same(t, f, "cache off", 0, 1)
	testing.expectf(t, s.hits == 0, "nothing reused with the cache off: %v", s)
}

@(private = "file")
FX_MASK_PAGE :: `<!doctype html><html><head><style>
html, body { margin: 0; background: #fff; font-size: 13px }
.bg { position: relative; height: 240px; background: linear-gradient(90deg, #ff8787, #ffd43b 50%, #4dabf7) }
#m { position: absolute; left: 20px; top: 20px; width: 120px; height: 80px; background: #2b8a3e;
     mask-image: linear-gradient(90deg, #000, transparent) }
#mf { position: absolute; left: 170px; top: 20px; width: 120px; height: 80px; background: #e8590c; filter: blur(2px) hue-rotate(40deg);
      -webkit-mask: radial-gradient(circle, #000 40%, transparent 60%) center / 80px 80px no-repeat }
#outer { position: absolute; left: 20px; top: 130px; width: 300px; height: 60px; filter: saturate(1.4) }
#clip { font-size: 30px; background: linear-gradient(90deg, #c92a2a, #1864ab); background-clip: text; -webkit-background-clip: text;
        color: transparent }
.long { height: 600px }
</style></head><body><div class="bg"><div id="m">masked</div><div id="mf"></div>
<div id="outer"><div id="clip">Clipped text</div></div></div><div class="long"></div></body></html>`

// Masked groups are kept with their mask (the toolkit keeps the masked result): the same pixels as direct drawing,
// reused while scrolling; a mask that changes (mask-mode here) draws its group again; a box with background-clip: text
// inside a filtered group is kept with the text that masks it.
@(test)
kept_masked_effects_match_direct_drawing :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)   // the compositor's state (compositor_test.odin)
	defer sync.mutex_unlock(&compositor_test_lock)
	page_render_test_lock()
	defer page_render_test_unlock()
	f := new(Fx_Cx)
	defer free(f)
	if !fx_open(f, FX_MASK_PAGE) { testing.fail_now(t, "no D3D11 device (WARP) or font") }
	defer fx_close(f)
	fx_paint(f, false)
	s := fx_same(t, f, "kept masks")
	testing.expectf(t, s.hits >= 3 && s.misses == 0, "every masked group and the clipped text's group reused: %v", s)
	s = fx_same(t, f, "masks scrolled", 17, 1)
	testing.expectf(t, s.hits >= 3 && s.misses == 0, "scrolling reuses them: %v", s)

	// the mask of #m becomes a luminance mask (black: nothing shows): drawn again, as drawing it directly
	m := dom.find_by_id(f.doc, "m")
	modes := []style.Mask_Mode{.Luminance}
	for &b in f.l.boxes {
		if b.node != m || b.cs == nil { continue }
		nc := new(style.Computed, context.temp_allocator)
		nc^ = b.cs^
		nc.mask_modes = modes
		b.cs = nc
	}
	for &it in f.l.items {
		if it.node != m || it.cs == nil { continue }
		nc := new(style.Computed, context.temp_allocator)
		nc^ = it.cs^
		nc.mask_modes = modes
		it.cs = nc
	}
	f.l.restyled += 1
	f.l.passes[.Refresh] += 1
	s = fx_same(t, f, "a mask changed", 17, 1)
	testing.expectf(t, s.misses >= 1 && s.hits >= 2, "the changed mask is drawn again, the others reused: %v", s)
	fx_same(t, f, "masks settled again", 0)
}

// Filters apply in the coordinates of their box: blur(2px) on a box scaled 4 times blurs 8 px of the page (its
// group is drawn in device space), one not transformed keeps the page's scale.
@(test)
filter_lengths_follow_the_transform :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	page_render_test_lock()
	defer page_render_test_unlock()
	f := new(Fx_Cx)
	defer free(f)
	if !fx_open(f, `<body style="margin:0"><div id=a style="width:20px;height:20px;transform:scale(4);filter:blur(2px)"></div><div id=b style="width:20px;height:20px;filter:blur(2px)"></div></body>`) { testing.fail_now(t, "no D3D11 device (WARP) or font") }
	defer fx_close(f)
	v := lay.view_make(&f.l, {f32(FX_SIZE.x), f32(FX_SIZE.y)}, 0, cull = false)
	e := Effects{l = &f.l, v = &v}
	scales: [2]f32
	for &g in f.l.groups {
		id, _ := dom.get_attribute(f.doc, f.l.boxes[g.box].node, "id")
		if id == "a" { scales[0] = filter_scale(&e, &g) }
		if id == "b" { scales[1] = filter_scale(&e, &g) }
	}
	testing.expectf(t, abs(scales[0] - 4) < 0.001 && scales[1] == 1, "scaled 4 times, untransformed: %v", scales)
}

// Static filtered groups keep their cached effect key when an unrelated <canvas> updates on the same page.
@(test)
kept_effects_survive_unrelated_canvas_updates :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	page_render_test_lock()
	defer page_render_test_unlock()
	f := new(Fx_Cx)
	defer free(f)
	if !fx_open(f, `<!doctype html><html><body style="margin:0"><div id="card" style="width:80px;height:40px;background:#40c057;filter:drop-shadow(0 3px 3px rgba(0,0,0,0.4))">hi</div><canvas id="c" width="64" height="64"></canvas></body></html>`) {
		testing.fail_now(t, "no renderer or font")
	}
	defer fx_close(f)
	fx_paint(f, false)
	s0 := fx_same(t, f, "static filter with sibling canvas")
	testing.expectf(t, s0.hits >= 1 && s0.misses == 0, "static filtered group hits cache: %v", s0)
	// Confirm fx_cache_begin does not mix global canvas generation into the salt.
	size := draw.Vec2{f32(FX_SIZE.x), f32(FX_SIZE.y)}
	v := lay.view_make(&f.l, size, 0, cull = false)
	e := Effects{l = &f.l, v = &v, screen = lay.Rect{{0, 0}, size}}
	c := comp_of(&f.l)
	e.groups = plan_groups(&e)
	fxc1, fxc2: Fx_Cache
	fx_cache_begin(&fxc1, c, &e, e.screen)
	fx_cache_begin(&fxc2, c, &e, e.screen)
	testing.expect_value(t, fxc1.salt, fxc2.salt)
	testing.expect(t, len(fxc1.key) > 0 && fxc1.key[0] == fxc2.key[0], "filtered group key stays identical across frames")
}
