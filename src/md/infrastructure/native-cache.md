# Release libraries

Linux uses the same Nix outputs for the tests, the portable package and the installed browser.
One CI job populates cache.froment.software before the Linux jobs fan out. The Rust library
does not depend on the Odin sources. A JavaScript change must not repeat a fat-LTO build.
The portable package still links its own executable. The installed browser uses Nix runtime paths.

Windows needs MSVC archives. GitHub lets a tag read the default branch's cache but not another tag's cache.
The normal tests need the quick profile. Build the release profile on master
when its inputs change so shipping tags can reuse it without slowing down those tests.

Use the same setup action as the release. Its Rust version, profile and native stamp
select the library. Path filters only control when to warm the cache. If a tag misses,
the release still builds the exact library it needs.
