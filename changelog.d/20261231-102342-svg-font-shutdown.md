type: Fixed

**Close Wren during SVG font discovery.** On Windows, closing Wren stops the search for SVG fonts after the current font file.
On all platforms, an SVG decode that sees cancellation before rasterization skips that work.
