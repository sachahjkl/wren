# Release libraries

GitHub lets a tag read the default branch's cache but not another tag's cache.
The normal tests need the quick profile. Build the release profile on master
when its inputs change so shipping tags can reuse it without slowing down those tests.

Use the same setup action as the release. Its Rust version, profile and native stamp
select the library. Path filters only control when to warm the cache. If a tag misses,
the release still builds the exact library it needs.

On Linux the package job receives its JavaScript image as an artifact. Restoring a
test image over it changes what ships. Only quick builds cache the generated image
and Cargo intermediates. A release only needs the final library and stamp.
