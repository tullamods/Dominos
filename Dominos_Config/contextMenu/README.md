# Context Menus

A bar's menu, opened from config mode. Menus and config mode are siblings:
neither requires the other's files, and they meet only at the points below.

## The owner

Whatever a menu edits. Today that's a bar. A definition's `get` and `set` name
methods on the owner, or are functions of it (see `MenuMixin:Resolve`). Core
writes the bar definitions (`core/contextMenu.lua`), and plugins add their own.

Controls see only `GetValue`, `SetValue`, `Resolve` and `Localize`.

## Config mode

- Config mode -> menus: `bar:ShowMenu()`, nothing else.
- Menus -> config mode: `CONTEXT_MENU_SHOWN` and `CONTEXT_MENU_HIDDEN`, which
  mark the bar as being edited.
- Menus close themselves on `CONFIG_MODE_DISABLED` (left open, they could
  change bars in combat) and on `LAYOUT_UNLOADING`.
- A write reaches config mode through core's `BAR_*` callbacks, like any other
  change.

## Staying current

A menu re-reads its controls after its own `SetValue`, and when its bar fires
a `BAR_*` callback, so a change made elsewhere (opacity from config mode's
mouse wheel) shows in it. Both go through `Manager:MarkDirty`, one refresh of
every open menu next frame.
