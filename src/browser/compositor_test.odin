package browser

import "core:fmt"
import "core:log"
import "core:math"
import "core:strings"
import "core:sync"
import "core:testing"
import "toolkit:draw"
import "toolkit:font"
import "toolkit:render"
import config "toolkit:config"
import "wb:base"
import "wb:dom"
import "wb:html"
import lay "wb:layout"
import "wb:style"

// The compositor (retained pictures) against direct drawing, on an offscreen renderer (WARP): the same pixels for
// representative pages, scrolled, with moving transforms, changed paint values and partial layout changes; and what it
// records each time (nothing for a scroll or a transform, one chunk for a color).

@(private = "file")
Cx :: struct {
	r:     render.Renderer,
	fonts: font.State,
	face:  font.Font_Id,
	dc:    draw.Context,
	doc:   ^dom.Document,
	eng:   ^style.Engine,
	st:    ^style.Styled,
	l:     Layout,
	prefs: config.Prefs,
	real:  bool,             // the browser's text stack (DirectWrite cascades, shaping, bidi) instead of a fake one
	m:     Measure,
	ss:    style.Settings,
}

COMP_SIZE :: [2]int{360, 300}

@(private = "file")
cx_font :: proc(user: rawptr, families: []string, weight: u16, italic: bool) -> lay.Font { return lay.Font((^Cx)(user).face) }
@(private = "file")
cx_width :: proc(user: rawptr, f: lay.Font, size: f32, text: string) -> f32 { return font.text_width(&(^Cx)(user).fonts, font.Font_Id(f), size, text) }
@(private = "file")
cx_metrics :: proc(user: rawptr, f: lay.Font, size: f32) -> lay.Font_Metrics { return {ascent = 0.8 * size, descent = 0.2 * size, x_height = 0.5 * size} }

@(private = "file")
cx_layout :: proc(f: ^Cx) {
	api := lay.Text_Api{user = f, font = cx_font, width = cx_width, metrics = cx_metrics}
	if f.real { api = page_text_api(&the_app.page_render.fonts, &f.m, &f.ss) }
	lay.run(&f.l, lay.Input{doc = f.doc, styled = f.st, settings = &the_app.page_render.settings,
		text = api,
		viewport = {f32(COMP_SIZE.x), f32(COMP_SIZE.y)}, scale = 1, band_h = 256})
}

@(private = "file")
cx_open :: proc(f: ^Cx, src: string, real := false) -> bool {
	f.prefs = config.prefs_make()
	register_all_prefs(&f.prefs)
	s := render_settings_from_prefs(&f.prefs)
	if !render.init_offscreen(&f.r, COMP_SIZE, software = true, space = s.space) { return false }
	render.set_text_rendering(&f.r, s.text)
	font.init(&f.fonts)
	ok: bool
	f.face, ok = font.load_embedded(&f.fonts, font.FALLBACK_UI_DATA)
	if real {
		f.real = true
		ui, uok := font.load_system(&f.fonts, "Segoe UI")
		if !uok { ui, uok = font.load_embedded(&f.fonts, font.FALLBACK_UI_DATA) }
		if !uok { return false }
		page_fonts_init(&the_app.page_render.fonts, &f.fonts, ui)
		f.ss = style.settings_default()
	}
	draw.init(&f.dc, &f.r, &f.fonts)
	the_app.page_render.settings = lay.settings_from_prefs(&f.prefs)
	the_app.effects_settings = effects_settings_from_prefs(&f.prefs)
	the_app.compositor_settings = compositor_settings_from_prefs(&f.prefs)
	the_app.compositor_settings.chunk_items = 8   // several chunks even on a small page
	the_app.compositor_settings.settle_ms = 0   // record right after each layout pass
	f.doc = dom.document_create(nil)
	html.parse_into(f.doc, f.doc.root, transmute([]byte)src, 2_000_000)
	ss := style.settings_default()
	f.eng = style.engine_make(ss)
	style.settings_destroy(&ss)
	style.sync_document_sheets(f.eng, f.doc, "about:test")
	f.st = style.compute_styles(f.eng, f.doc, {})
	cx_layout(f)
	return ok
}

@(private = "file")
cx_close :: proc(f: ^Cx) {
	layout_destroy(&f.l)
	style.styled_destroy(f.st)
	style.engine_destroy(f.eng)
	dom.document_destroy(f.doc)
	draw.destroy(&f.dc)
	render.destroy(&f.r)
	if f.real {
		page_fonts_destroy(&the_app.page_render.fonts)
		style.settings_destroy(&f.ss)
	}
	font.destroy(&f.fonts)
	config.prefs_destroy(&f.prefs)
}

@(private = "file")
cx_paint :: proc(f: ^Cx, composited: bool, scroll: f32 = 0) -> []u8 {
	the_app.compositor_settings.enabled = composited
	the_app.compositor_settings.settle_ms = 0
	size := draw.Vec2{f32(COMP_SIZE.x), f32(COMP_SIZE.y)}
	draw.begin_frame(&f.dc, size)
	render.frame_begin(&f.r, {1, 1, 1, 1})
	paint(&f.l, &f.dc, f.doc, {0, 0}, size, scroll, {{0, 0}, size})
	draw.end_frame(&f.dc)
	render.frame_end(&f.r)
	return render.read_pixels(&f.r, context.temp_allocator)
}

@(private = "file")
cx_diff :: proc(a, b: []u8) -> (worst, count: int) {
	for i in 0 ..< len(a) {
		d := abs(int(a[i]) - int(b[i]))
		worst = max(worst, d)
		if d > 0 { count += 1 }
	}
	return
}

// Composited, then direct: the same pixels (`tol`: worst channel difference allowed, for content drawn under rotations,
// whose matrices are composed in another order).
@(private = "file")
cx_same :: proc(t: ^testing.T, f: ^Cx, what: string, scroll: f32 = 0, tol := 1, loc := #caller_location) -> (recorded: int) {
	a := cx_paint(f, true, scroll)
	recorded = composite_stats.recorded
	stats := composite_stats
	b := cx_paint(f, false, scroll)
	worst, count := cx_diff(a, b)
	log.infof("%s: %d of %d bytes differ, worst %d; %v", what, count, len(a), worst, stats)
	// Under Vulkan (lavapipe on Linux), a replayed scroll matrix can shift a single conic-gradient or rounded-edge
	// pixel by 1 ULP; keep exact `worst <= tol` on Direct3D 12 and allow at most a couple of seam pixels on Vulkan.
	ok := worst <= tol
	if render.renderer_backend(&f.r) == .Vulkan {
		if !ok && count <= 8 && worst <= 24 { ok = true }
	}
	testing.expectf(t, ok, "%s: composited differs from direct drawing (%d bytes, worst %d; %v)", what, count, worst, stats, loc = loc)
	testing.expectf(t, stats.replayed > 0, "%s: something was replayed (%v)", what, stats, loc = loc)
	return
}

COMP_PAGE :: `<!doctype html><html><head><style>
html, body { margin: 0; background: #f4f6fb; font-size: 13px; color: #1d2433 }
.row { display: flex; gap: 8px; padding: 6px }
.card { width: 70px; height: 46px; border-radius: 9px; background: #4dabf7; border: 2px solid #1c7ed6; box-shadow: 0 3px 6px rgba(0,0,0,.3) }
.lin { background: linear-gradient(45deg, red, gold 40%, blue) }
.rad { background: radial-gradient(circle at 30% 40%, #fff, #e64980 60%, #5f3dc4) }
.con { background: conic-gradient(from 30deg, red, yellow, lime, aqua, blue, magenta, red) }
.rep { background: repeating-linear-gradient(90deg, #333 0 4px, #ddd 4px 9px) }
.inset { background: #fff; box-shadow: inset 2px 3px 6px 1px rgba(0,0,0,.5) }
.layers { background: linear-gradient(rgba(255,255,255,.6), transparent), radial-gradient(#ffd43b, #f08c00) }
.clip { width: 120px; height: 60px; overflow: hidden; border-radius: 16px; border: 3px solid #364fc7 }
.clip p { margin: 4px 8px }
.scroll { width: 140px; height: 70px; overflow: auto; border: 1px solid #888 }
.scroll div { height: 18px; margin: 2px; background: #d0bfff }
.ghost { opacity: .6; position: relative; width: 60px; height: 40px }
.ghost div { position: absolute; width: 36px; height: 30px; background: #e03131 }
.ghost div + div { left: 20px; top: 8px; background: #1971c2 }
ul { margin: 4px 24px } li { text-decoration: underline }
.out { outline: 2px dashed #e8590c; outline-offset: 2px; display: inline-block; padding: 2px }
.tall { height: 400px; background: linear-gradient(#fff, #c5f6fa) }
.cols { column-count: 3; column-gap: 12px; column-rule: 2px dashed #e03131; width: 300px }
.cols div { height: 90px; background: #b2f2bb }
.vert { writing-mode: vertical-rl; height: 70px; width: 90px; border: 1px solid #888 }
</style></head><body>
<div class="cols"><div></div>Text in columns, and more text to go in the other columns, so that each of them shows something.</div>
<div class="vert">Vertical 縦書き <u>text</u></div>
<div class="row"><div class="card"></div><div class="card lin"></div><div class="card rad"></div><div class="card con"></div></div>
<div class="row"><div class="card rep"></div><div class="card inset"></div><div class="card layers"></div><div class="ghost"><div></div><div></div></div></div>
<div class="row"><div class="clip"><p>Clipped text inside a rounded box that hides what overflows it.</p></div>
<div class="scroll" id="sc"><div>one</div><div>two</div><div>three</div><div>four</div><div>five</div><div>six</div></div></div>
<ul><li>first item</li><li>second item</li></ul><p>Plain <b>bold</b> <span class="out">outlined</span> text.</p>
<div class="tall"></div>
</body></html>`

// One test: the scenarios switch the compositor on and off.
// The compositor's state is the process's (its layer cache, the frame clock, settle_ms): its tests run one at a time
// (the test runner runs tests on several threads; one test's frame reset another's cache under it). effects_cache_test.odin
// takes it too.
compositor_test_lock: sync.Mutex

@(test)
compositor_matches_direct_drawing :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	page_render_test_lock()
	defer page_render_test_unlock()
	composited_pages(t)
	transforms_move_slots(t)
	recording_follows_changes(t)
	multilingual_text(t)
	masks_clip_text_fieldset(t)
}

MASK_PAGE :: `<!doctype html><html><head><style>
html, body { margin: 0; background: #fff; font-size: 13px; color: #111 }
.row { display: flex; gap: 8px; padding: 6px }
.b { width: 60px; height: 40px; background: linear-gradient(90deg, #e03131, #1c7ed6) }
#fade { mask-image: linear-gradient(to right, black, transparent) }
#dot { background: #2b8a3e; -webkit-mask: radial-gradient(circle, black 49%, transparent 51%) center / 30px 30px no-repeat }
#lum { mask-image: linear-gradient(white, black); mask-mode: luminance }
#xor { mask-image: linear-gradient(black, black), linear-gradient(90deg, black 50%, transparent 50%); mask-size: 100% 50%, 100% 100%; mask-repeat: no-repeat; mask-composite: exclude }
#op { opacity: .5; mask-image: linear-gradient(black, transparent) }
.ct { font: bold 30px sans-serif; background: linear-gradient(90deg, #f00, #00f); -webkit-background-clip: text; background-clip: text; color: transparent; padding: 0 4px; display: inline-block }
fieldset { margin: 6px; border: 3px solid #364fc7; padding: 4px 10px; width: 200px }
legend { margin-left: 12px; padding: 0 6px; font-size: 16px }
#fs2 { border-width: 3px; padding: 4px 10px }
#lg2 { line-height: 20px; color: #fff }
.long { height: 500px }
</style></head><body>
<div class="row"><div class="b" id="fade"></div><div class="b" id="dot"></div><div class="b" id="lum"></div><div class="b" id="xor"></div><div class="b" id="op"></div></div>
<div class="ct" id="ct">Fire <span>text</span></div>
<fieldset id="fs"><legend id="lg">Navigation</legend>content of the fieldset</fieldset>
<fieldset id="fs2"><legend id="lg2">Navigation</legend>x</fieldset>
<div class="long"></div>
</body></html>`

// Masks (gradients, luminance, composition, under opacity), background-clip: text and a fieldset's legend: the
// compositor draws what direct drawing draws, and what it draws is masked.
@(private = "file")
masks_clip_text_fieldset :: proc(t: ^testing.T) {
	f := new(Cx)
	defer free(f)
	if !cx_open(f, MASK_PAGE) { testing.fail_now(t, "no D3D11 device (WARP) or font") }
	defer cx_close(f)
	cx_paint(f, false)
	cx_same(t, f, "masks, clip text, fieldset")
	again := cx_same(t, f, "masks scrolled", 9)
	testing.expectf(t, again == 0, "scrolling masked content records nothing (%d)", again)
	img := cx_paint(f, false)
	px :: proc(img: []u8, x, y: f32) -> [3]int {
		o := (int(y) * COMP_SIZE.x + int(x)) * 4
		return {int(img[o]), int(img[o + 1]), int(img[o + 2])}
	}
	rect :: proc(f: ^Cx, id: string) -> lay.Rect {
		r, _ := lay.box_of(&f.l, dom.find_by_id(f.doc, id), {f32(COMP_SIZE.x), f32(COMP_SIZE.y)}, 0)
		return r.border
	}
	// fade: opaque red on the left, white on the right
	fr := rect(f, "fade")
	l, r := px(img, fr.min.x + 2, fr.min.y + 20), px(img, fr.max.x - 1, fr.min.y + 20)
	testing.expectf(t, l[0] > 200 && l[1] < 70, "masked start %v", l)
	testing.expectf(t, r[0] > 240 && r[1] > 240 && r[2] > 240, "masked end %v", r)
	// a 30 px disc in the middle of the green box: green at its center, white in the corners
	dr := rect(f, "dot")
	cpx := px(img, (dr.min.x + dr.max.x) * 0.5, (dr.min.y + dr.max.y) * 0.5)
	corner := px(img, dr.min.x + 3, dr.min.y + 3)
	testing.expectf(t, cpx[1] > 100 && cpx[0] < 80, "disc center %v", cpx)
	testing.expectf(t, corner == {255, 255, 255}, "outside the disc %v", corner)
	// luminance: the top shows, the bottom does not
	lr := rect(f, "lum")
	top, bottom := px(img, lr.min.x + 30, lr.min.y + 2), px(img, lr.min.x + 30, lr.max.y - 2)
	testing.expectf(t, top[1] < 120 && bottom[0] > 235 && bottom[1] > 235, "luminance mask top %v bottom %v", top, bottom)
	// exclude: the top half minus its left half, plus the bottom-left quarter
	xr := rect(f, "xor")
	tl, tr := px(img, xr.min.x + 10, xr.min.y + 10), px(img, xr.max.x - 10, xr.min.y + 10)
	bl, br := px(img, xr.min.x + 10, xr.max.y - 10), px(img, xr.max.x - 10, xr.max.y - 10)
	testing.expectf(t, tl == {255, 255, 255} && tr != {255, 255, 255} && bl != {255, 255, 255} && br == {255, 255, 255}, "exclude: %v %v %v %v", tl, tr, bl, br)
	// clip text: the gradient through the glyphs, the box itself white, no gray of the text color
	cr := rect(f, "ct")
	colored, gray := 0, 0
	for y := cr.min.y; y < cr.max.y; y += 1 {
		for x := cr.min.x; x < cr.max.x; x += 1 {
			p := px(img, x, y)
			if p[1] < 60 && (p[0] > 150 || p[2] > 150) { colored += 1 }
			if abs(p[0] - p[1]) < 12 && abs(p[1] - p[2]) < 12 && p[0] < 180 { gray += 1 }
		}
	}
	testing.expectf(t, colored > 150 && gray < 5, "background-clip: text: %d gradient pixels, %d gray", colored, gray)
	testing.expectf(t, px(img, cr.max.x - 2, cr.min.y + 2) == {255, 255, 255}, "around the glyphs the box shows nothing")
	// the fieldset's top border runs through the legend's middle, interrupted behind it
	fs, lg := rect(f, "fs"), rect(f, "lg")
	mid := (lg.min.y + lg.max.y) * 0.5
	testing.expectf(t, lg.min.y < fs.min.y + 2 && lg.min.x > fs.min.x + 20, "the legend is on the top border (%v in %v)", lg, fs)
	border := px(img, fs.min.x + 6, mid)
	testing.expectf(t, border[2] > 150 && border[0] < 90, "top border at the legend's middle %v", border)
	testing.expectf(t, px(img, lg.min.x + 1, mid) == {255, 255, 255}, "the border stops at the legend's border box %v", px(img, lg.min.x + 1, mid))
	above := px(img, fs.min.x + 6, fs.min.y + 1)
	testing.expectf(t, above == {255, 255, 255}, "above the moved border: nothing %v", above)
	// a border through the legend's middle at a fractional y (a 20 px legend on a 3 px border: 8.5 px down): the pixel
	// row the border only partly covers is not drawn behind the legend either (its text is white: all white)
	fs2, lg2 := rect(f, "fs2"), rect(f, "lg2")
	shift, _, ok := lay.fieldset_border(&f.l, lay.box_index(&f.l, dom.find_by_id(f.doc, "fs2")))
	testing.expectf(t, ok && shift != f32(int(shift)), "a fractional shift (%v)", shift)
	for composited in ([2]bool{false, true}) {
		pic := cx_paint(f, composited)
		leaked := 0
		for y := fs2.min.y; y < lg2.max.y; y += 1 {
			for x := lg2.min.x + 1; x < lg2.max.x - 1; x += 1 {
				if px(pic, x, y) != {255, 255, 255} { leaked += 1 }
			}
		}
		testing.expectf(t, leaked == 0, "composited %v: %d pixels of the border behind the legend %v", composited, leaked, lg2)
	}
}

@(private = "file")
composited_pages :: proc(t: ^testing.T) {
	f := new(Cx)
	defer free(f)
	if !cx_open(f, COMP_PAGE) { testing.fail_now(t, "no D3D11 device (WARP) or font") }
	defer cx_close(f)
	cx_paint(f, false)   // the glyph atlas fills in the same order for both
	first := cx_same(t, f, "first frame")
	testing.expectf(t, first > 2, "several chunks recorded (%d)", first)
	cx_same(t, f, "scrolled down", 57)   // records what comes into view
	// the document scrolls back between both: only the replay matrix changes
	again := cx_same(t, f, "scrolled", 30)
	testing.expectf(t, again == 0, "scrolling records nothing (%d)", again)
	// a container scrolls: one slot changes
	sc := dom.find_by_id(f.doc, "sc")
	f.l.scroll[sc] = {0, 23}
	moved := cx_same(t, f, "container scrolled")
	testing.expectf(t, moved == 0, "scrolling a container records nothing (%d)", moved)
	// the document scrolls across: as down, only the replay matrix changes
	lay.set_doc_scroll_x(&f.l, 11)
	across := cx_same(t, f, "scrolled across", 30)
	testing.expectf(t, across == 0, "scrolling across records nothing (%d)", across)
	lay.set_doc_scroll_x(&f.l, 0)
}

TRANSFORM_PAGE :: `<!doctype html><html><head><style>
html, body { margin: 0; background: #fff; font-size: 13px }
.t { margin: 30px; width: 120px; height: 60px; background: #ffd8a8; border: 2px solid #e8590c; border-radius: 10px; transform: rotate(12deg) }
.u { margin: 10px 40px; width: 100px; height: 40px; background: #b2f2bb; transform: translate(20px, 4px) }
.f { position: fixed; right: 4px; bottom: 4px; width: 50px; height: 30px; background: #e64980 }
.s { position: sticky; top: 0; height: 20px; background: #845ef7 }
.long { height: 900px }
</style></head><body><div class="s">sticky</div><div class="t">Turned <b>text</b></div><div class="u">moved</div><div class="f"></div><div class="long"></div></body></html>`

@(private = "file")
transforms_move_slots :: proc(t: ^testing.T) {
	f := new(Cx)
	defer free(f)
	if !cx_open(f, TRANSFORM_PAGE) { testing.fail_now(t, "no D3D11 device (WARP) or font") }
	defer cx_close(f)
	cx_paint(f, false)
	cx_same(t, f, "transformed page", 0, 2)
	cx_same(t, f, "scrolled under fixed and sticky boxes", 40, 2)
	// a transform animation: the refresh path gives the space another matrix
	turned := -1
	for &sp, i in f.l.spaces { if sp.kind == .Transform && sp.data.transform.mat[1] != 0 { turned = i } }
	testing.expect(t, turned >= 0)
	f.l.spaces[turned].data.transform.mat = lay.mat_mul(f.l.spaces[turned].data.transform.mat, lay.Matrix{0.96, 0.28, -0.28, 0.96, 0, 0})
	f.l.passes[.Refresh] += 1
	n := cx_same(t, f, "rotated further", 40, 2)
	testing.expectf(t, n == 0, "a moved transform records nothing (%d)", n)
}

@(private = "file")
recording_follows_changes :: proc(t: ^testing.T) {
	sb := strings.builder_make(context.temp_allocator)
	strings.write_string(&sb, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff; font-size: 12px } p { margin: 2px 6px; padding: 1px; background: #e7f5ff }</style></head><body>`)
	for i in 0 ..< 60 { fmt.sbprintf(&sb, `<p id="p%d">Paragraph %d with a little text.</p>`, i, i) }
	strings.write_string(&sb, `</body></html>`)
	f := new(Cx)
	defer free(f)
	if !cx_open(f, strings.to_string(sb)) { testing.fail_now(t, "no D3D11 device (WARP) or font") }
	defer cx_close(f)
	at :: 650   // paragraphs 32 to 47 show
	cx_paint(f, false, at)
	total := cx_same(t, f, "paragraphs", at)
	c := comps[&f.l]
	testing.expectf(t, total >= 4 && len(c.chunks) >= 4, "several chunks (%d recorded, %d chunks)", total, len(c.chunks))
	// a paint value changes (a new style record for one paragraph, as a hover restyle gives): one chunk records again
	p44 := dom.find_by_id(f.doc, "p44")
	for &it in f.l.items {
		if it.node != p44 || it.kind != .Box { continue }
		nc := new(style.Computed, context.temp_allocator)
		nc^ = it.cs^
		nc.background_color = {1, 0.8, 0.2, 1}
		it.cs = nc
	}
	f.l.restyled += 1
	f.l.passes[.Refresh] += 1
	n := cx_same(t, f, "a background color changed", at)
	testing.expectf(t, n == 1, "one chunk recorded again (%d)", n)
	// a layout pass that changes one paragraph's text: the chunks before it keep their pictures
	// pictures by content, before
	versions := make(map[u64]u64, len(c.chunks), context.temp_allocator)
	for ch in c.chunks { if ch.recorded && ch.pic != nil { versions[ch.sig] = ch.pic.version } }
	dom.set_text_content(f.doc, dom.find_by_id(f.doc, "p40"), "Paragraph forty, longer now: it wraps onto a second line because it holds much more text than before.")
	old := f.st
	f.st = style.compute_styles(f.eng, f.doc, {})
	cx_layout(f)
	style.styled_destroy(old)
	m := cx_same(t, f, "after a layout pass", at)
	c = comps[&f.l]
	kept, changed := 0, 0
	for ch in c.chunks {
		if !ch.visible || ch.immediate { continue }
		if v, ok := versions[ch.sig]; ok {
			kept += 1
			testing.expectf(t, ch.pic.version == v, "chunk [%d, %d): same content, not recorded again", ch.first, ch.end)
		} else {
			changed += 1
		}
	}
	testing.expectf(t, kept > 0 && m == changed, "a layout pass records the changed chunks only (%d recorded, %d changed, %d kept, %d before)", m, changed, kept, total)
}

// Text through the browser's text stack: fallback (the arrow in a Latin font, emoji), ligatures, bidi (an Arabic
// paragraph with digits and Latin), color emoji with modifiers and ZWJ sequences, letter-spacing, justification,
// small caps, and text rotated and scaled by a transform (rasterized at its screen size in the picture as directly).
TEXT_PAGE :: `<!doctype html><html><head><style>
html, body { margin: 0; background: #fff; color: #111; font: 15px 'Segoe UI' }
p { margin: 3px 6px }
.sp { letter-spacing: 2px; word-spacing: 4px }
.j { text-align: justify; width: 220px }
.t { margin: 18px 30px; width: 200px; transform: rotate(-8deg) scale(1.3); background: #fff3bf }
.sc { font-variant: small-caps }
.long { height: 600px }
</style></head><body>
<p>office &#x2190; back, affluent fjords</p>
<p dir="rtl">&#x645;&#x631;&#x62D;&#x628;&#x627; &#x628;&#x627;&#x644;&#x639;&#x627;&#x644;&#x645; 123 abc</p>
<p>emoji &#x1F600;&#x1F44D;&#x1F3FD; family &#x1F468;&#x200D;&#x1F469;&#x200D;&#x1F467; &#x5E9;&#x5DC;&#x5D5;&#x5DD; end</p>
<p class="sp">spaced out words</p>
<p class="j">justified text that wraps onto more than one line in this narrow box</p>
<div class="t">Turned &#x639;&#x631;&#x628;&#x64A; &#x1F600; text</div>
<p class="sc">Small Caps Here</p>
<div class="long"></div>
</body></html>`

@(private = "file")
multilingual_text :: proc(t: ^testing.T) {
	f := new(Cx)
	defer free(f)
	if !cx_open(f, TEXT_PAGE, real = true) { testing.fail_now(t, "no D3D11 device (WARP) or Segoe UI") }
	defer cx_close(f)
	cx_paint(f, false)   // the glyph atlas fills in the same order for both
	cx_same(t, f, "multilingual text", 0, 2)
	again := cx_same(t, f, "multilingual text scrolled", 31, 2)
	testing.expectf(t, again == 0, "scrolling text records nothing (%d)", again)
	// the atlas pages its glyphs are on are cleared: every picture with text is stale and records again
	font.clear_atlas(&f.fonts)
	n := cx_same(t, f, "after the glyph atlas was cleared", 31, 2)
	testing.expectf(t, n > 0, "pictures with text recorded again (%d)", n)
}
////////////////////////////////
// 3D planes: the same pixels composited and drawn directly, and what is on screen where it should be.

@(private = "file")
cx_px :: proc(img: []u8, x, y: int) -> [4]int {
	o := (y * COMP_SIZE.x + x) * 4
	return {int(img[o]), int(img[o + 1]), int(img[o + 2]), int(img[o + 3])}
}

@(test)
planes_paint_members_of_a_3d_context :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 700px; width: 340px; height: 280px; position: relative }
		.root { position: absolute; left: 40px; top: 30px; width: 120px; height: 120px; transform-style: preserve-3d }
		.m { position: absolute; inset: 0; background: rgb(255, 0, 0) }
		.n { position: absolute; left: 150px; top: 0; width: 60px; height: 60px; background: rgb(0, 0, 255); transform: translateZ(10px) }
		</style></head><body><div class=stage><div class=root><div class=m style="transform:translateZ(1px)"></div><div class=n></div></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	for composited in ([]bool{true, false}) {
		img := cx_paint(&f, composited)
		testing.expectf(t, cx_px(img, 100, 90) == {255, 0, 0, 255}, "composited %v: the member plane shows: %v", composited, cx_px(img, 100, 90))
		testing.expectf(t, cx_px(img, 220, 50) == {0, 0, 255, 255}, "composited %v: the second member (outside its root's own box) shows: %v", composited, cx_px(img, 220, 50))
	}
}
// Planes: a plane whose content did not change is kept: tilting it again records nothing and draws nothing again, and the
// pixels are the ones direct drawing gives.
@(test)
planes_tilt_is_a_matrix_only :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 500px; width: 340px; height: 280px; position: relative }
		.card { position: absolute; left: 60px; top: 50px; width: 200px; height: 120px; background: linear-gradient(135deg, #e03131, #1971c2); border-radius: 12px; transform: rotateY(20deg) }
		</style></head><body><div class=stage><div class=card>Card</div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	// settle: recorded, then drawn twice so the toolkit keeps the layer
	for _ in 0 ..< 3 { cx_paint(&f, true) }
	card := &f.l.spaces[0]
	card_i := i32(0)
	for &sp, si in f.l.spaces { if lay.space_is_plane(&sp) { card, card_i = &sp, i32(si) } }
	testing.expect(t, lay.space_is_plane(card), "the card is a plane")
	for deg in ([]f32{30, 40, 50}) {
		a := deg * 3.1415927 / 180
		co, si := math.cos(a), math.sin(a)
		// rotateY(deg) about the middle of the card: translate(c) * rotateY * translate(-c)
		c := lay.Vec2{f.l.boxes[card.box].abs.x + 100, f.l.boxes[card.box].abs.y + 60}
		ry := style.Matrix4{co, 0, -si, 0, 0, 1, 0, 0, si, 0, co, 0, 0, 0, 0, 1}
		lay.space_plane(&f.l, card_i).mat4 = style.m4_mul(style.m4_translate(c.x, c.y, 0), style.m4_mul(ry, style.m4_translate(-c.x, -c.y, 0)))
		img := cx_paint(&f, true)
		stats := composite_stats
		kept := draw.layer_cache_stats(&f.dc)
		testing.expectf(t, stats.recorded == 0, "%v degrees: nothing is recorded again (%v)", deg, stats)
		testing.expectf(t, kept.hits >= 1 && kept.misses == 0, "%v degrees: the plane comes from the cache (%v)", deg, kept)
		// the same frame with nothing kept: drawn again, the same pixels (at the scale the plane has while it moves: at rest it
		// would be rasterized sharper)
		for k, v in plane_mem { plane_mem[k] = Plane_Mem{scale = v.scale, mat = 0, ms = v.ms} }
		draw.set_layer_cache(&f.dc, 0)
		again := cx_paint(&f, true)
		draw.set_layer_cache(&f.dc, draw.LAYER_CACHE_DEFAULT_BUDGET)
		worst, count := cx_diff(img, again)
		testing.expectf(t, worst <= 1, "%v degrees: kept plane differs from drawing it (%d bytes, worst %d)", deg, count, worst)
		for _ in 0 ..< 2 { cx_paint(&f, true) }   // (kept again for the next angle)
	}
}

// backface-visibility: hidden hides what faces away inside a preserve-3d context; a layer lifted above a tilted card stays
// above it whatever the tilt (it is drawn after the plane it rides on).
@(test)
planes_backfaces_and_depth_order :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 600px; width: 340px; height: 280px; position: relative }
		.flip { position: absolute; left: 20px; top: 20px; width: 120px; height: 120px; transform-style: preserve-3d; transform: rotateY(180deg) }
		.face { position: absolute; inset: 0; backface-visibility: hidden; background: rgb(255, 0, 0) }
		.back { position: absolute; inset: 0; backface-visibility: hidden; background: rgb(0, 160, 0); transform: rotateY(180deg) }
		.scene { position: absolute; left: 180px; top: 20px; width: 140px; height: 140px; transform-style: preserve-3d; transform: rotateX(55deg) rotateY(40deg) }
		.base { position: absolute; inset: 0; background: rgb(255, 0, 0) }
		.lift { position: absolute; left: 40px; top: 40px; width: 60px; height: 60px; background: rgb(0, 0, 255); transform: translateZ(25px) }
		</style></head><body><div class=stage><div class=flip><div class=face></div><div class=back></div></div>
		<div class=scene><div class=base></div><div class=lift></div></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	for composited in ([]bool{true, false}) {
		img := cx_paint(&f, composited)
		// the card is turned over: its green back shows, its red front does not
		p := cx_px(img, 80, 80)
		testing.expectf(t, p[1] > 150 && p[0] < 40, "composited %v: the back shows where the front faces away: %v", composited, p)
		// the lifted layer is above the base at its own projected middle
		v := lay.view_make(&f.l, {f32(COMP_SIZE.x), f32(COMP_SIZE.y)}, 0, cull = false)
		var_lift: lay.Box
		for &b in f.l.boxes { if .Plane in b.flags && b.cs != nil && b.cs.width.v == 60 { var_lift = b } }
		mid, ok := lay.plane_project(&f.l, &v, var_lift.space, {var_lift.abs.x + 30, var_lift.abs.y + 30})
		testing.expect(t, ok)
		q := cx_px(img, int(mid.x), int(mid.y))
		testing.expectf(t, q[2] > 200 && q[0] < 60, "composited %v: the lifted layer is over its base at %v: %v", composited, mid, q)
	}
}

// A face with backface-visibility: hidden that is turned away is not painted at all (open_plane counts it in planes_culled). The same page
// with the face visible skips none, and both show the same picture (the back is over where the front would be).
@(test)
planes_a_hidden_turned_away_face_is_not_painted :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	layers: [2]int
	pictures: [2][]u8   // (the temporary allocator's)
	for hidden, k in ([]bool{true, false}) {
		f: Cx
		page := strings.concatenate({`<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
			.stage { perspective: 600px; width: 200px; height: 200px; position: relative }
			.flip { position: absolute; left: 20px; top: 20px; width: 120px; height: 120px; transform-style: preserve-3d; transform: rotateY(180deg) }
			.face { position: absolute; inset: 0; background: rgb(255, 0, 0); `, hidden ? "backface-visibility: hidden" : "", ` }
			.back { position: absolute; inset: 0; background: rgb(0, 160, 0); transform: rotateY(180deg) translateZ(1px) }
			</style></head><body><div class=stage><div class=flip><div class=face></div><div class=back></div></div></div></body></html>`}, context.temp_allocator)
		if !cx_open(&f, page) {
			cx_close(&f)
			testing.fail_now(t, "no device")
		}
		before := planes_culled
		for _ in 0 ..< 3 { cx_paint(&f, true) }
		img := cx_paint(&f, true)
		layers[k] = planes_culled - before
		pictures[k] = img
		cx_close(&f)
	}
	testing.expectf(t, layers[0] == 4 && layers[1] == 0, "the hidden face is skipped at each of the four frames, the visible one never (%d with it hidden, %d visible)", layers[0], layers[1])
	worst, count := cx_diff(pictures[0], pictures[1])
	testing.expectf(t, worst <= 1, "the same picture (%d bytes differ, worst %d)", count, worst)
}

// Planes that cut through each other: two members of a preserve-3d context in an X (rotateY +45 and -45 about the same axis)
// are split along their line of intersection, each in front on its own side.
@(test)
planes_cutting_through_each_other_are_split :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 600px; width: 340px; height: 280px; position: relative }
		.root { position: absolute; left: 100px; top: 60px; width: 120px; height: 120px; transform-style: preserve-3d }
		.a, .b { position: absolute; inset: 0 }
		.a { background: rgb(255, 0, 0); transform: rotateY(45deg) }
		.b { background: rgb(0, 0, 255); transform: rotateY(-45deg) }
		</style></head><body><div class=stage><div class=root><div class=a></div><div class=b></div></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	for composited in ([]bool{true, false}) {
		img := cx_paint(&f, composited)
		testing.expectf(t, cx_px(img, 140, 120)[0] > 240 && cx_px(img, 140, 120)[2] < 20, "composited %v: left of the crossing is the first plane: %v", composited, cx_px(img, 140, 120))
		testing.expectf(t, cx_px(img, 180, 120)[2] > 240 && cx_px(img, 180, 120)[0] < 20, "composited %v: right of the crossing is the second plane: %v", composited, cx_px(img, 180, 120))
	}
}

// mix-blend-mode and backdrop-filter on a plane act on the projected quad.
@(test)
planes_blend_and_backdrop_filter :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 600px; width: 340px; height: 280px; position: relative; background: repeating-linear-gradient(90deg, #000 0 4px, #fff 4px 8px) }
		.m { position: absolute; left: 20px; top: 20px; width: 120px; height: 100px; background: rgb(128, 128, 128); mix-blend-mode: multiply; transform: rotateY(25deg) }
		.g { position: absolute; left: 200px; top: 20px; width: 120px; height: 100px; border-radius: 20px; backdrop-filter: blur(8px); transform: rotateY(25deg) }
		</style></head><body><div class=stage><div class=m></div><div class=g></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	for composited in ([]bool{true, false}) {
		img := cx_paint(&f, composited)
		// multiply: black stripes stay black, white ones become the gray of the plane
		whites, blacks, grays := 0, 0, 0
		for x in 60 ..< 100 {
			p := cx_px(img, x, 70)
			if p[0] < 8 { blacks += 1 }
			if p[0] > 110 && p[0] < 145 { grays += 1 }
			if p[0] > 245 { whites += 1 }
		}
		testing.expectf(t, blacks > 12 && grays > 12 && whites == 0, "composited %v: multiply on the turned plane: %d black, %d gray, %d white", composited, blacks, grays, whites)
		// backdrop blur: inside the glass the stripes are gone, outside they stay
		lo, hi := 255, 0
		for x in 235 ..< 275 {
			v := cx_px(img, x, 70)[0]
			lo, hi = min(lo, v), max(hi, v)
		}
		testing.expectf(t, hi - lo < 90, "composited %v: the glass blurs what is under it (levels %d..%d)", composited, lo, hi)
		lo, hi = 255, 0
		for x in 160 ..< 180 {
			v := cx_px(img, x, 70)[0]
			lo, hi = min(lo, v), max(hi, v)
		}
		testing.expectf(t, hi - lo > 240, "composited %v: outside the glass the stripes stay (levels %d..%d)", composited, lo, hi)
	}
}

// A form control painted in a plane: the pointer maps back through the projection (and the layer's texel map and the stack's
// transform), exactly, to the coordinates its content rect is in.
@(test)
planes_painted_control_projection :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><body>x`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	// frame -> screen: a 50 degree turn about the y axis with a 300 px perspective, about (100, 80)
	a := f32(50 * math.PI / 180)
	co, si := math.cos(a), math.sin(a)
	ry := style.Matrix4{co, 0, -si, 0, 0, 1, 0, 0, si, 0, co, 0, 0, 0, 0, 1}
	pers := style.IDENTITY_MATRIX4
	pers[11] = -1.0 / 300
	m := style.m4_mul(style.m4_translate(100, 80, 0), style.m4_mul(pers, style.m4_mul(ry, style.m4_translate(-100, -80, 0))))
	draw.begin_frame(&f.dc, {f32(COMP_SIZE.x), f32(COMP_SIZE.y)})
	ctl_plane = Ctl_Plane{ok = true, h = lay.plane_h3(m)}
	defer ctl_plane = {}
	draw.push_plane(&f.dc, draw.Rect{{10, 20}, {210, 140}}, 2)
	draw.push_transform(&f.dc, draw.affine_translate({5, 7}))
	fwd, inv, ok := painted_projection(&f.dc, draw.current_transform(&f.dc))
	testing.expect(t, ok)
	for u in ([]lay.Vec2{{40, 50}, {10, 20}, {180, 110}, {95, 66}}) {
		p, pok := lay.h3_apply(fwd, u)
		want, _ := lay.h3_apply(ctl_plane.h, u + lay.Vec2{5, 7})
		testing.expectf(t, pok && math.abs(p.x - want.x) < 0.01 && math.abs(p.y - want.y) < 0.01, "%v goes where the plane puts it: %v, want %v", u, p, want)
		back, bok := lay.h3_apply(inv, p)
		testing.expectf(t, bok && math.abs(back.x - u.x) < 0.01 && math.abs(back.y - u.y) < 0.01, "the pointer at %v is back at %v, want %v", p, back, u)
	}
	draw.pop_transform(&f.dc)
	draw.discard_plane(&f.dc, draw.pop_plane(&f.dc))
	draw.end_frame(&f.dc)
}

// The density a plane's projection asks for is the larger singular value of the Jacobian (the smaller is the stretch along the
// slant): both match finite differences, and the scale steps are a quarter octave.
@(test)
planes_density_is_the_jacobian :: proc(t: ^testing.T) {
	test_app(t)
	a := f32(60 * math.PI / 180)
	co, si := math.cos(a), math.sin(a)
	ry := style.Matrix4{co, 0, -si, 0, 0, 1, 0, 0, si, 0, co, 0, 0, 0, 0, 1}
	pers := style.IDENTITY_MATRIX4
	pers[11] = -1.0 / 250
	m := style.m4_mul(style.m4_translate(150, 100, 0), style.m4_mul(pers, style.m4_mul(ry, style.m4_translate(-100, -60, 0))))
	proj :: proc(m: style.Matrix4, p: lay.Vec2) -> lay.Vec2 {
		h := style.m4_apply(m, p.x, p.y, 0)
		return {h[0] / h[3], h[1] / h[3]}
	}
	for p in ([]lay.Vec2{{0, 0}, {200, 0}, {200, 120}, {100, 60}, {10, 100}}) {
		h := style.m4_apply(m, p.x, p.y, 0)
		got, got_least := plane_density_at(m, Plane_Vert{p, {h[0], h[1], h[3]}})
		e := f32(0.01)
		dx := (proj(m, p + lay.Vec2{e, 0}) - proj(m, p - lay.Vec2{e, 0})) / (2 * e)
		dy := (proj(m, p + lay.Vec2{0, e}) - proj(m, p - lay.Vec2{0, e})) / (2 * e)
		g11, g12, g22 := dx.x * dx.x + dx.y * dx.y, dx.x * dy.x + dx.y * dy.y, dy.x * dy.x + dy.y * dy.y
		root := math.sqrt((g11 - g22) * (g11 - g22) + 4 * g12 * g12)
		want, want_least := math.sqrt(0.5 * (g11 + g22 + root)), math.sqrt(0.5 * (g11 + g22 - root))
		testing.expectf(t, math.abs(got - want) < 0.01 * want, "density at %v: %.4f, finite differences %.4f", p, got, want)
		testing.expectf(t, math.abs(got_least - want_least) < 0.01 * want, "along the slant at %v: %.4f, finite differences %.4f", p, got_least, want_least)
	}
	testing.expect(t, quantize_scale(1.0001) == 1 && quantize_scale(0.5) == 0.5 && math.abs(quantize_scale(1.3) - 1.4142135) < 1e-4)
	// the polygon that shows: a plane partly behind the eye is cut at the eye plane, the rest by the screen
	poly := plane_visible_polygon(m, lay.Rect{{-400, -300}, {600, 400}}, lay.Rect{{0, 0}, {360, 300}})
	testing.expect(t, len(poly) >= 3)
	for v in poly {
		testing.expectf(t, v.h[2] > 0 && v.h[0] >= -0.01 * v.h[2] && v.h[0] <= 360.01 * v.h[2] && v.h[1] >= -0.01 * v.h[2] && v.h[1] <= 300.01 * v.h[2], "the vertex %v is on the screen", v)
	}
}

// A card of 440 x 277 css px (perspective 900px, device scale 1.75) tilted by a pointer at most (rotateX 14deg, rotateY 18deg) is
// shown nowhere reduced enough to need mip levels: its layer, rasterized again at every frame of the tilt, builds none. Turned further
// it builds them once the slant is more than the anisotropic taps take.
@(test)
planes_tilted_by_the_pointer_build_no_mips :: proc(t: ^testing.T) {
	test_app(t)
	W, H, PERSPECTIVE, DPR, TAPS :: 440, 277.4, 900, 1.75, 8
	card :: proc(ax, ay: f32) -> style.Matrix4 {
		rad :: math.PI / 180
		cx, sx, cy, sy := math.cos(ax * rad), math.sin(ax * rad), math.cos(ay * rad), math.sin(ay * rad)
		rx := style.Matrix4{1, 0, 0, 0, 0, cx, sx, 0, 0, -sx, cx, 0, 0, 0, 0, 1}
		ry := style.Matrix4{cy, 0, -sy, 0, 0, 1, 0, 0, sy, 0, cy, 0, 0, 0, 0, 1}
		pers := style.IDENTITY_MATRIX4
		pers[11] = -1.0 / PERSPECTIVE
		about_middle := style.m4_mul(style.m4_translate(W / 2, H / 2, 0), style.m4_mul(pers, style.m4_mul(rx, style.m4_mul(ry, style.m4_translate(-W / 2, -H / 2, 0)))))
		return style.m4_mul(style.m4_scale(DPR, DPR, 1), about_middle)
	}
	needs :: proc(m: style.Matrix4) -> bool {
		poly := plane_visible_polygon(m, lay.Rect{{0, 0}, {W, H}}, lay.Rect{{-1e9, -1e9}, {1e9, 1e9}})
		density: f32
		for v in poly { d, _ := plane_density_at(m, v); density = max(density, d) }
		return plane_needs_mips(m, poly, quantize_scale(density), TAPS)
	}
	for tilt in ([][2]f32{{0, 0}, {14, 18}, {-14, -18}, {14, -18}}) {
		testing.expectf(t, !needs(card(tilt.x, tilt.y)), "tilted by %v degrees the card needs no mip levels", tilt)
	}
	testing.expect(t, !needs(card(0, 80)), "turned 80 degrees the anisotropic taps take the slant")
	testing.expect(t, needs(card(0, 88)), "nearly edge-on it needs them")
}

// A plane turned toward the viewer so that perspective makes its near edge much larger than the layout size is rasterized
// denser than 1 (it stays sharp), and one too big for the layer budget is rasterized for the part that shows, still dense.
@(test)
planes_are_rasterized_as_dense_as_they_show :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 260px; width: 360px; height: 300px; position: relative; overflow: hidden }
		.card { position: absolute; left: 80px; top: 60px; width: 200px; height: 120px; background: linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255)); transform: translateZ(120px) rotateY(55deg) }
		.big { position: absolute; left: -1400px; top: -1400px; width: 3200px; height: 3200px; background: linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255)); transform: rotateY(8deg) }
		</style></head><body><div class=stage><div class=card></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	clear(&plane_mem)
	cx_paint(&f, true)
	best: f32
	for _, v in plane_mem { best = max(best, v.scale) }
	testing.expectf(t, best >= 1.4, "the card nearer than its size is rasterized denser than 1 (%.2f)", best)
	// the same on a page with a plane much bigger than the budget: the part that shows is rasterized, at a scale of at least 1
	clear(&plane_mem)
	the_app.plane_settings.layer_bytes = 6 << 20
	cx_close(&f)
	f = {}
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 900px; width: 360px; height: 300px; position: relative; overflow: hidden }
		.big { position: absolute; left: -1400px; top: -1400px; width: 3200px; height: 3200px; background: linear-gradient(90deg, rgb(255, 0, 0), rgb(0, 0, 255)); transform: rotateY(8deg) }
		</style></head><body><div class=stage><div class=big></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	img := cx_paint(&f, true)
	p := cx_px(img, 180, 150)
	testing.expectf(t, p[0] > 20 && p[2] > 20 && p[1] < 12, "the visible part of the big plane is drawn: %v", p)
	best = 0
	for _, v in plane_mem { best = max(best, v.scale) }
	testing.expectf(t, best >= 0.9, "...at full density, not scaled down to fit (%.2f)", best)
}

// While a plane moves it keeps the scale it was rasterized at (no new layer at every frame); once its matrix has held still for
// settle_ms it is rasterized at the scale it needs.
@(test)
planes_keep_their_scale_while_moving_and_sharpen_at_rest :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 300px; width: 360px; height: 300px; position: relative }
		.card { position: absolute; left: 60px; top: 50px; width: 200px; height: 120px; background: linear-gradient(135deg, #e03131, #1971c2); transform: rotateY(1deg) }
		</style></head><body><div class=stage><div class=card></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	clear(&plane_mem)
	scale_now :: proc() -> f32 {
		s: f32
		for _, v in plane_mem { s = max(s, v.scale) }
		return s
	}
	cx_paint(&f, true)
	cx_paint(&f, true)
	at_rest := scale_now()
	card := &f.l.spaces[0]
	card_i := i32(0)
	for &sp, si in f.l.spaces { if lay.space_is_plane(&sp) { card, card_i = &sp, i32(si) } }
	a := f32(50 * math.PI / 180)
	co, si := math.cos(a), math.sin(a)
	c := lay.Vec2{f.l.boxes[card.box].abs.x + 100, f.l.boxes[card.box].abs.y + 60}
	ry := style.Matrix4{co, 0, -si, 0, 0, 1, 0, 0, si, 0, co, 0, 0, 0, 0, 1}
	lay.space_plane(&f.l, card_i).mat4 = style.m4_mul(style.m4_translate(c.x, c.y, 0), style.m4_mul(ry, style.m4_translate(-c.x, -c.y, 0)))
	cx_paint(&f, true)
	moving := scale_now()
	// a frame without a move between two moves (a pointer that drives the tilt): the scale holds
	cx_paint(&f, true)
	paused := scale_now()
	pacer_of(the_app).frame_ms += the_app.plane_settings.settle_ms
	cx_paint(&f, true)
	settled := scale_now()
	testing.expectf(t, at_rest <= 1.2, "at 1 degree the card needs about 1 texel per pixel (%.2f)", at_rest)
	testing.expectf(t, moving == at_rest, "the first frame of the move keeps the scale (%.2f, was %.2f)", moving, at_rest)
	testing.expectf(t, paused == moving, "a frame still for less than settle_ms keeps it (%.2f, was %.2f)", paused, moving)
	testing.expectf(t, settled > moving * 1.2, "still for settle_ms, it is rasterized at the scale it needs (%.2f, was %.2f)", settled, moving)
}

// A flat 3D child on a plain 3D parent is composited on its own: animating it draws the parent again not at all (its layer
// comes from the cache), and z-order is kept (what the parent paints after the child is over it).
@(test)
planes_flat_child_does_not_draw_its_parent_again :: proc(t: ^testing.T) {
	test_app(t)
	sync.mutex_lock(&compositor_test_lock)
	defer sync.mutex_unlock(&compositor_test_lock)
	f: Cx
	if !cx_open(&f, `<!doctype html><html><head><style>html, body { margin: 0; background: #fff }
		.stage { perspective: 800px; width: 360px; height: 300px; position: relative }
		.parent { position: absolute; left: 20px; top: 20px; width: 300px; height: 240px; background: rgb(200, 200, 255); transform: rotateY(12deg) }
		.pre { position: absolute; left: 10px; top: 10px; width: 80px; height: 50px; background: rgb(255, 0, 0) }
		.child { position: absolute; left: 110px; top: 60px; width: 90px; height: 90px; background: rgb(0, 160, 0); transform: rotateX(20deg) }
		.post { position: absolute; left: 150px; top: 100px; width: 90px; height: 60px; background: rgb(0, 0, 255) }
		</style></head><body><div class=stage><div class=parent><div class=pre></div><div class=child></div><div class=post></div></div></div></body></html>`) {
		cx_close(&f)
		testing.fail_now(t, "no device")
	}
	defer cx_close(&f)
	for _ in 0 ..< 3 { cx_paint(&f, true) }
	child: ^lay.Space
	child_i := lay.NONE
	for &sp, si in f.l.spaces { if lay.space_is_plane(&sp) && f.l.boxes[sp.box].cs != nil && f.l.boxes[sp.box].cs.width.v == 90 { child, child_i = &sp, i32(si) } }
	testing.expect(t, child != nil, "the child is a plane")
	if child == nil { return }
	base_mat := lay.space_plane(&f.l, child_i).mat4
	c := lay.Vec2{f.l.boxes[child.box].abs.x + 45, f.l.boxes[child.box].abs.y + 45}
	for deg in ([]f32{30, 40, 50, 60}) {
		a := deg * math.PI / 180
		co, si := math.cos(a), math.sin(a)
		rx := style.Matrix4{1, 0, 0, 0, 0, co, si, 0, 0, -si, co, 0, 0, 0, 0, 1}
		lay.space_plane(&f.l, child_i).mat4 = style.m4_mul(style.m4_translate(c.x, c.y, 0), style.m4_mul(rx, style.m4_translate(-c.x, -c.y, 0)))
		img := cx_paint(&f, true)
		stats := draw.layer_cache_stats(&f.dc)
		testing.expectf(t, composite_stats.recorded == 0 && stats.misses == 0 && stats.hits >= 3, "%v degrees: nothing is drawn again, parent segments and child come from the cache (%v)", deg, stats)
		// z-order: the child over the parent's content before it, the blue block (painted after) over the child
		testing.expectf(t, cx_px(img, 60, 60)[0] > 240 && cx_px(img, 60, 60)[1] < 20, "%v degrees: the content before the child shows: %v", deg, cx_px(img, 60, 60))
		blue := cx_px(img, 205, 160)
		testing.expectf(t, blue[2] > 240 && blue[0] < 20, "%v degrees: what the parent paints after the child is over it: %v", deg, blue)
		_ = base_mat
		for _ in 0 ..< 2 { cx_paint(&f, true) }
	}
	// the same pixels with the child drawn into its parent's layer (the preference off), but for resampling at the edges
	img := cx_paint(&f, true)
	the_app.plane_settings.detach = false   // (the test's App)
	again := cx_paint(&f, false)
	worst, count := cx_diff(img, again)
	log.infof("detached vs merged: %d bytes differ, worst %d", count, worst)
	inside := 0
	for y in 120 ..< 180 { for x in 110 ..< 150 {
		a, b := cx_px(img, x, y), cx_px(again, x, y)
		if abs(a[0] - b[0]) > 24 || abs(a[1] - b[1]) > 24 || abs(a[2] - b[2]) > 24 { inside += 1 }
	} }
	testing.expectf(t, inside < 40, "inside the child both ways give the same picture (%d pixels differ)", inside)
}

// Flat CSR storage in compute_floors and node_items_make produces exact clip chains and node item lists across rebuilds.
@(test)
compositor_csr_floors_and_node_items :: proc(t: ^testing.T) {
	l: Layout
	defer lay.destroy(&l)
	defer composite_forget(&l)
	c := comp_of(&l)

	// Clip tree: 0 -> 1 -> 2, plus independent root clip 3.
	append(&l.clips,
		lay.Clip{parent = lay.NONE},
		lay.Clip{parent = 0},
		lay.Clip{parent = 1},
		lay.Clip{parent = lay.NONE},
	)
	append(&l.boxes,
		lay.Box{clip = 0},
		lay.Box{clip = 1},
		lay.Box{clip = 2},
		lay.Box{clip = 3},
	)
	// Group 0: [0]; Group 1 extends 0: [0, 1]; Group 2 breaks prefix on 1: [0, 1, 3]; Group 3 breaks prefix on 2: [0, 1, 3, 0, 1, 2].
	append(&l.groups,
		lay.Group{parent = lay.NONE, box = 0},
		lay.Group{parent = 0, box = 1},
		lay.Group{parent = 1, box = 3},
		lay.Group{parent = 2, box = 2},
	)
	compute_floors(c, &l)
	eq_i32 :: proc(a, b: []i32) -> bool {
		if len(a) != len(b) { return false }
		for v, i in a { if v != b[i] { return false } }
		return true
	}
	testing.expect_value(t, len(c.floor_start), 5)
	testing.expect(t, eq_i32(comp_floor_clips(c, 0), {0}))
	testing.expect(t, eq_i32(comp_floor_clips(c, 1), {0, 1}))
	testing.expect(t, eq_i32(comp_floor_clips(c, 2), {0, 1, 3}))
	testing.expect(t, eq_i32(comp_floor_clips(c, 3), {0, 1, 3, 0, 1, 2}))
	testing.expect(t, comp_floor_clips(c, -1) == nil && comp_floor_clips(c, 99) == nil)

	chain := make([dynamic]i32, 0, 8, context.temp_allocator)
	it_ext := lay.Display_Item{group = 1, clip = 2}
	testing.expect(t, eq_i32(local_clips(c, &l, &it_ext, &chain), {2}))
	it_brk := lay.Display_Item{group = 1, clip = 3}
	testing.expect(t, eq_i32(local_clips(c, &l, &it_brk, &chain), {3}))

	// Shrink groups and rebuild CSR floors.
	resize(&l.groups, 1)
	compute_floors(c, &l)
	testing.expect_value(t, len(c.floor_start), 2)
	testing.expect(t, eq_i32(comp_floor_clips(c, 0), {0}))

	// Interleaved items per DOM node, including NIL_HANDLE entries.
	h1 := base.handle_make(1, 1)
	h2 := base.handle_make(2, 1)
	h3 := base.handle_make(3, 1)
	append(&l.items,
		lay.Display_Item{node = h1},
		lay.Display_Item{node = base.NIL_HANDLE},
		lay.Display_Item{node = h2},
		lay.Display_Item{node = h1},
		lay.Display_Item{node = h3},
		lay.Display_Item{node = h1},
		lay.Display_Item{node = h3},
	)
	node_items_make(c, &l)
	testing.expect(t, c.node_items_ok)
	testing.expect_value(t, len(c.node_item_ranges), 3)
	testing.expect_value(t, len(c.node_item_list), 6)
	r1 := c.node_item_ranges[h1]
	r2 := c.node_item_ranges[h2]
	r3 := c.node_item_ranges[h3]
	testing.expect(t, eq_i32(c.node_item_list[r1[0]:r1[1]], {0, 3, 5}))
	testing.expect(t, eq_i32(c.node_item_list[r2[0]:r2[1]], {2}))
	testing.expect(t, eq_i32(c.node_item_list[r3[0]:r3[1]], {4, 6}))

	// Rebuild CSR node items after shrinking display list.
	resize(&l.items, 2)
	node_items_make(c, &l)
	testing.expect_value(t, len(c.node_item_ranges), 1)
	testing.expect_value(t, len(c.node_item_list), 1)
	r1 = c.node_item_ranges[h1]
	testing.expect(t, eq_i32(c.node_item_list[r1[0]:r1[1]], {0}))
}

