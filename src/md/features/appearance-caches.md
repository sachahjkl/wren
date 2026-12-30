# Browser appearance and palette caches

The page's system appearance is separate from the selected browser theme. A system change refreshes page
settings without replacing an explicit theme. The window loop uses cached serials and appearance values.
Do not defer a platform query to a callback on that loop.

On Windows, prepare the first color snapshot before opening the window. The registry watcher arms its
notifications before reading the next snapshot. It replaces unread values, since the latest appearance wins.
If the startup worker cannot start, roll back before creating a window. This keeps theme selection
from priming Trame's system cache during the first frame.
Three slots keep the writer, the reader and the published value separate without a lock or an allocation.
Trame owns the light or dark preference. Read its cached serial independently of the color snapshot so
the order of the registry notice and the native window event does not matter.
Selection painting uses the same cached system colors as page settings.

The command registry has a fixed shape. Build the palette's row and page indexes once. A shortcut change
updates the Vault command in place so every palette keeps a valid table. Publish nothing from a failed
allocation. If a window cannot allocate its disabled flags, it offers no commands until it can track their state.
