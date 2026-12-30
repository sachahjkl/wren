# macOS app icon

The macOS bundle uses a 1024 × 1024 PNG as its icon source. The amber and development
logo commands write `assets/logo.png` and `assets/dev/logo.png`, respectively. Render each from the same
full-detail drawing and use the existing cubic downsampling to keep smooth
edges. The 512-pixel PNG is already a downsampled output.

Keep the bundle sources separate from the hicolor sizes and Windows ICO entries.
The development disk image uses the blue bird that the same build shows inside the browser.
Keep both PNGs in the checkout so the packaging job needs no graphics generator.
