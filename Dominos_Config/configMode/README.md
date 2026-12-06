# Config Mode

What's shown while bars are unlocked. How it got this way is in
`.docs/config-mode-structure.md`.

## Files

- `shell.xml`: loads every script, then declares the root frame
  (`DominosConfigMode`) with its `Backdrop` and `Overlay`.
- `shell.lua`: `ShellMixin`, the root frame's mixin. Owns the backdrop, the
  overlay, the state, the drag frames and the refresh. Every write to a bar
  goes through it.
- `barSnapshots.lua`: plain tables, one per bar. `Build` works out docked
  groups and where outlines merge. It's pure, with specs.
- `dragFrame/frame.lua`: the button over each bar. Draws from its snapshot
  and passes input on to the shell.
- `dragFrame/border.lua`, `dragFrame/label.lua`: painters. They keep nothing
  but their widgets, and `Paint` takes everything it draws.
- `guides.lua`: the alignment grid, and the drag's snap guides, snap target
  outline and position feedback.
- `snap.lua`: grid lines and `Snap:Solve`. Pure, with specs.
- `input.lua`: the nudge keys, and repeating held ones.
- `shortNames.lua`: short bar names that differ from every other bar's. Pure,
  with specs.
- `help.lua`: the help dialog.

## The loop

1. Something changes: a bar fires a `BAR_*` event, or a state writer runs.
2. `MarkDirty` schedules one redraw next frame, however many changes come in.
3. `Refresh` reads every bar into its snapshot (`ReadBarSnapshots`), runs
   `BarSnapshots:Build`, then `DragFrame:Render` on each drag frame.

`Render` draws from the snapshot alone, never the drag frame's own rect, which
can lag behind the bar's.

The overlay's `OnUpdate` is the clock. It ends feedback and nudge windows once
their end times pass, rebuilds the drag frames after `BAR_ACQUIRED` or
`BAR_RELEASED`, and follows a drag. It only runs while shown, so hiding stops
all of it.

The drag itself is drawn by `Guides`, live as the cursor moves, outside the
refresh. Every way a drag ends calls `Guides:HideDrag`.

## State

The shell's `state` is the only copy. Its writers live in `shell.lua`'s State,
Dragging and Cycling sections. Each one marks dirty, and the refresh copies
what it needs into the snapshots.

- `hovered`: the bar under the cursor, as `OnEnter`, `OnLeave` and cycling
  report it.
- `nudge`: `{ bar, endTime }`. After a nudge the keys stay on that bar for a
  moment, since nudging moves it out from under the cursor.
- `selected`: bar -> true while its menu is open. Menus close on their own, so
  `StopInteractions` leaves it alone.
- `feedback`: `{ bar, text, preview, endTime }`. Text on a change (position,
  opacity, shown / hidden), shown on the bar's label for a moment. `preview`
  leaves the fill off too, so an opacity change shows. A new one replaces the
  old.
- `drag`: the bar, where it started, whether it's moved, and the cursor and
  skip modifier `UpdateDrag` last saw.
- `focused`: the dragged bar, else the nudged one, else the hovered one. It's
  highlighted, raised, and gets the keys. Only `UpdateFocused` writes it, and
  anything that writes `hovered`, `nudge` or `drag` calls it after.

Combat leaves config mode for good. `PLAYER_REGEN_DISABLED` fires just before
lockdown, so hiding can still drop a dragged bar (snap and all) and lock.

## Bar snapshots

Read from the bar:

- `bar`, and `left`, `bottom`, `width`, `height`: its rect in pixels from the
  screen's bottom left, so bars at different scales line up. A bar just made
  or shown can have no rect for a frame or two; the snapshot keeps its last
  one, and the refresh retries for half a second.
- `shown`, `strata`, `level`: draw order.
- `host`: the snapshot of the bar it's docked to, from `Frame:GetDockHost`
  (attached and saved both), so what's drawn as docked is what placement and
  linked opacity treat as docked. Once a drag has moved, the dragged bar has
  no host.

Copied from the state: `focused`, `selected`, `feedbackText`, `preview`,
`dragged` (moved, so the guides show where it lands and the label clears).

Filled by `Build`:

- `highlighted`: focused, or docked under the focused bar, so what a drag
  would move.
- `grouped`: docked, or docked to.
- `isAnchor`: the top of a docked group, docked to nothing itself.
- `covered`: where the bars its outline merges with touch it. Left out of the
  border.
- `seams`: the part of `covered` it draws a faint seam for, so each seam is
  drawn once.

Spans are flat start, end pairs sorted by start (`{ 0, 10, 20, 30 }` is 0-10
and 20-30), one list per edge, in pixels from the bar's top left. Top and
bottom run left to right, left and right top to bottom.

Snapshots live on the drag frames so they pool with them, but only
the shell and `Build` write them.

## Groups and outlines

- Docking counts every bar, shown or hidden, since a hidden host still moves
  its group.
- Outlines merge only between bars that are both shown or both hidden, so a
  hidden bar splits a shown group where it sits.
- Highlighted bars merge apart from the rest of their group.
- A selected bar gets its own whole outline.
- Of two bars, the later draws their seam, so drag frames are sorted by bar id
  to keep that stable.

Looks: loose bars get a thin border, groups a pixel heavier, highlighted bars
another pixel in white, the selected bar gold. Anchors are tinted. Hidden
bars are dashed and gray, sit below every shown bar, and only an anchor is
filled.

## Snapping

`Snap:Solve` works out where a rect would land without moving anything, so the
same answer is drawn while dragging and applied on drop.

1. Docking to a bar comes first: the nearest point pairing within reach.
   Docking reaches further than lines, and corner to corner further still, as
   Edit Mode's does.
2. Otherwise, per axis: sitting against a bar beside it, or the screen's edges
   and center, whichever is nearer. Then the grid, if it's shown.
3. Snapping against a bar is one axis only, the nearer, so it doesn't pull both
   ways at once. Two lines snap both.

With snapping off, or the skip modifier (alt, unless rebound) held, nothing
snaps. A click that doesn't move the bar puts back its placement, since
`StopMovingOrSizing` re-anchors it either way. A bar leaves its group on its
first real move, so clicking a docked bar doesn't split it for a frame.

## Drawing quirks

- Nothing that repaints goes inside an animation. Colors painted during an
  Alpha animation can stay on screen as they were while the geometry updates (a
  border segment kept a seam's color in its new place). So only the backdrop
  fades. The grid fades with it, with a line pool per color, so no line
  changes color mid fade.
- Solid border segments get their color from `SetColorTexture`, not the vertex
  color. A vertex alpha only change can be skipped, leaving the old alpha drawn
  until something else repaints.
- Drag frames are shown even before their bar has a rect. A shown drag frame
  lays out the bar it's attached to (hidden ones too), and its
  `OnSizeChanged` brings the refresh that reads it.
- Everything is worked out in whole screen pixels and only turned into ui
  units when placed.
