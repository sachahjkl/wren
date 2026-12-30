# A person's keys

The keymap is the toolkit's (`ext/trame/src/md/features/keymap.md`): `ui.Keymap`, the palette's recorder
(Ctrl+Enter) and aliases (Alt+Enter), the two settings `keys.custom` and `keys.aliases`. Wren only connects it.

- **The keymap lives in the command registry** (`Command_Registry.keymap`). Every window's `ui.State` points to it
  (`ui.keymap_use` in `standard_settings_watch`), and `standard_watch` reads and writes the two settings. It is freed
  with the registry, so no teardown path needs a second call.
- **The ids are known when the registry is built** (`commands_ready` calls `ui.keymap_known`), before the first key is
  read. A person's key then takes its chord from the first frame.
- **A generated id is ASCII** (`command_id_part`): "Rosé Pine" gives `view.theme.rose_pine`. An id with `é` failed
  `ui.command_ids_check`, and no key could be set for it.
- **Ctrl+Enter on a command is the toolkit's.** It opened a page command's page in a new tab before. That act is now
  the command `tab.open_page`, whose one argument is chosen from the pages the commands open (`Command.url`). Refused:
  one "in a new tab" twin per page command, which doubles a dozen lines of the palette, each label untranslatable.
  Refused: listing the built-in pages in the `/` source, where a plain search shows each page twice, as a command and
  as a page.

## Keys delivered to web pages

Trame maps Command to logical Ctrl for shared shortcuts on macOS. Wren keeps that mapping for browser shortcuts
and edit actions, including the key pairs sent by AppKit's Edit menu. When it builds a DOM keyboard event,
Wren uses Trame's physical hotkey conversion. Command sets Meta. Control sets Control, even when Command is held.
Each event uses its own modifier snapshot so a key release can report a different chord from its key press.
Trame must supply both physical flags on release because Wren cannot recover them from logical Ctrl.
The host and the JavaScript guest already share the DOM modifier bits. AppKit key equivalents that the menu
handles stay with the menu.

A listener can cancel the page's default action as before. An injected Ctrl chord without a system modifier still
sets Control. Pointer events keep their existing modifier mapping.
