# Formula runtime contracts

The initial non-inherited style groups share one virtual memory reservation until process exit.
Each group starts at the alignment in its Formula type descriptor. Commit and protect the entire
reservation at offset zero, where the base is aligned to the host page size. Protect the pages
with read permission only before the initialization gate publishes the groups.
Without that protection, a missed copy can change the defaults for all pages.

Computed CSS keyword serialization takes concrete enum values. Boxing an enum as `any` gives
the serializer the type of the box rather than the enum descriptor it needs.

The page's background job list tracks the embedded `Bg_Job`. A completion removes that same
member before applying the result. A job whose page has closed still frees its result.
