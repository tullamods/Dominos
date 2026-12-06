# Config Mode

What's drawn over the bars while they're unlocked: an outline and name over
each bar, a darkened screen with an optional alignment grid, snap guides while
dragging, and a dialog with its settings. Bars are moved by dragging or
nudging, and hidden, shown, faded or opened in their menu from here.

Dominos_Config loads on demand. The first `SetLock(false)` loads it, and
`shell.xml`'s frames load with it, so a player who never unlocks pays nothing.
Config mode only runs out of combat: entering combat locks.

## Files

The toc lists only `shell.xml`, which loads the rest in this order. Each file
is named for the one object it defines.

- `shell.xml`: loads every script, then declares the fonts, the drag frame
  template and the frame tree (below).
- `style.lua`: `Style`, the draw order. Strata and frame levels for every
  bar, the raised bar and the snap guides.
- `spanBorder.lua`, `caption.lua`: painters, made with
  `CreateAndInitFromMixin`. They keep nothing but their widgets, and `Paint`
  takes everything it draws.
- `barSnapshots.lua`: `BarSnapshots`, a plain table per bar, and what
  depends on more than one bar. `CreateAll` makes them in bar id order with
  names and short names, `Build` works out docked groups and where outlines
  merge, `GetDragTargets` what a drag can snap to. Pure.
- `snap.lua`: `Snap:Solve`, where a moving rect would land. Pure.
- `alignmentGrid.lua`: `AlignmentGrid`, the screen's and the grid's lines
  (pure), and `AlignmentGridMixin`, the grid drawn from them.
- `shortNames.lua`: short bar names that differ from every other bar's. Pure.
- `dragFrame.lua`: `DragFrameMixin`, the button over each bar. Draws the
  snapshot it's handed, and has no scripts of its own.
- `backdrop.lua`: `BackdropMixin`, which darkens the screen and fades.
- `snapGuides.lua`: `SnapGuidesMixin`, what a drag shows.
- `drag.lua`, `nudge.lua`: `DragMixin` and `NudgeMixin`, the gestures.
- `inputHandler.lua`: `InputHandlerMixin`. Turns the keys and every drag
  frame's mouse into shell intents, and draws the tooltip that names them.
- `dialog.lua`: `DialogMixin`, config mode's own window: the grid, Sticky
  Bars and Linked Opacity settings, with how to move bars in its title's
  tooltip. Its close button leaves config mode.
- `shell.lua`: `ShellMixin`, the root frame's. Owns everything else, the
  state, the gesture, the snapshots and drag frames, and the refresh.

Objects are Blizzard mixins throughout. A frame is declared in `shell.xml`
with its mixin and `OnLoad`; anything else with data is made with
`CreateAndInitFromMixin`; a module with no data is a table of functions.
Frame mixins live on the addon table, and are also exported as prefixed
globals (`DominosConfigModeShellMixin`), since only newer clients' XML can
name a mixin on the addon table (`<Mixin source="local">`). Lua code only uses
the addon table's. Once every client has that schema, the globals can go.

## The frame tree

```
DominosConfigMode       on UIParent, draws nothing (Shell)
├─ Backdrop             BACKGROUND, the shade and its fades (Backdrop)
│  └─ Grid              fades with the backdrop (AlignmentGrid)
└─ Overlay              shown while active and a layout is loaded
   ├─ InputHandler      gets every key while shown (InputHandler)
   ├─ SnapGuides        guide lines, Target, Feedback (SnapGuides)
   ├─ Dialog            (Dialog)
   └─ drag frames       pooled by the shell, one per bar (DragFrame)
```

The backdrop follows active (unlocked, out of combat), so it fades out after
the overlay hides and stays up across a layout unload. The overlay also needs
a loaded layout, and shows and hides at once. It draws nothing itself:
everything on it sets its own strata.

## Rules

- Only the shell writes its state. A gesture writes only itself and the bar
  it's moving.
- At most one gesture. Starting one finishes the one going.
- The input handler calls shell intents and never reads the state.
- Views (drag frames, snap guides, backdrop, grid) draw what they're handed
  and never know the shell.
- Painters depend on nothing, pure modules only on pure modules.
- Nothing reads another file at load time.
- Context menus are a sibling, not a part.
- Bars are read and written only through `Frame`'s public methods (below),
  never their settings or anchors.
- An inactive config mode does no work. Bar callbacks, grid callbacks, ui
  scale and display size are followed only while shown, snapshots are dropped
  on hide, hiding finishes the gesture, and every pool releases.

## Bars: the `Frame` contract

Core's `Frame` is config mode's API, so there's no layer in between. The bars
never know config mode exists.

- Reads, in screen pixels: `GetPixelRect`, `GetParentPixelSize`,
  `GetPixelPosition`. And `FrameIsShown`, `GetFrameAlpha`, `GetDisplayName`,
  `GetDescription`, `GetDisplayLayer`, `GetDisplayLevel`, `GetDockHost`.
- Placement: `StartMoving` / `StopMovingOrSizing` for a drag, then `Place`
  with the snap, or `RestorePlacement` for a click that didn't move it.
  `MoveByPixels` for a nudge. Each write saves, rounded to whole pixels.
  `Place` won't dock onto a bar that depends on the one moving, or one that's
  been freed.
- Other writes: `ShowFrame`, `HideFrame`, `SetFrameAlpha`, `ShowMenu`,
  `HideMenu`.
- Callbacks, while the overlay's shown: `BAR_PLACEMENT_UPDATED` (once per
  saved placement; bars docked under it moved too), `BAR_VISIBILITY_UPDATED`,
  `BAR_DISPLAY_LAYER_UPDATED`, `BAR_DISPLAY_LEVEL_UPDATED`, and
  `BAR_ACQUIRED` / `BAR_RELEASED` when a module makes or frees bars (a bar
  count change, the progress bars' one bar mode). They also fire as bars load
  and once per bar when a change reaches a group, so handlers only mark dirty.
  A bar list change rebuilds the drag frames on the next update, once the
  module's done.
- Size changes (columns, padding) come in through each drag frame's
  `OnSizeChanged`, hidden bars included. `Layout` runs for too many reasons
  to fire a callback from.

The config mode callbacks: `CONFIG_MODE_ENABLED` / `DISABLED`,
`LAYOUT_LOADED` / `UNLOADED` (a profile switch), `CONTEXT_MENU_SHOWN` /
`HIDDEN`, and `ALIGNMENT_GRID_ENABLED` / `SPACING_CHANGED` for the grid and
the dialog.

## The loop

```
input ──► shell intent ──► Frame write ──► BAR_* callback ─┐
                     └───► state write ────────────────────┤
                                                           ▼
                                           MarkDirty → next frame
                                                           ▼
             Refresh: read snapshots → BarSnapshots:Build → Render
```

1. Something changes: a bar fires a `BAR_*` callback, a state writer runs, or
   a drag first really moves.
2. `MarkDirty` schedules one redraw next frame, however many changes come in.
   One change can touch several bars (docking), so everything's redrawn.
3. `Refresh` reads every bar into its snapshot (`ReadBarSnapshots`), runs
   `BarSnapshots:Build`, then `DragFrame:Render` on each drag frame.

A refresh reads the bars once, up front. Nothing after that reads a frame's
rect: `Render` draws from the snapshot alone, never the drag frame's own size,
which can lag behind the bar's. An earlier version painted from drag frame
sizes, and merged outlines came out wrong after reopening config mode until
something else redrew them.

With about 30 bars a full refresh is cheap, as long as snapshots and scratch
tables are reused, so there's no partial refresh, no diffing, and no tiers.

Two things skip the loop: a drag, which `SnapGuides` draws as the cursor
moves, and the tooltip.

The overlay's `OnUpdate` is the clock. It ends feedback once its end time
passes, rebuilds the drag frames after `BAR_ACQUIRED` or `BAR_RELEASED`, and
runs the gesture's `Update`.

## State

The shell's `state` is the only copy. Its writers live in `shell.lua`'s State
and Gestures sections. Each one marks dirty, and the refresh copies what it
needs into the snapshots.

- `hovered`: the bar under the cursor, as `OnEnter`, `OnLeave` and cycling
  report it.
- `selected`: bar -> the order its menu opened in, while it's open. Menus
  close on their own, so `StopInteractions` leaves it alone.
- `feedback`: `{ bar, text, preview, endTime }`. Text on a change (position,
  opacity, shown / hidden), shown on the bar's caption for a moment. `preview`
  leaves the fill off too, so an opacity change shows. A new one replaces the
  old.
- `gesture`: the `Drag` or `Nudge` going, if any. Only `StartGesture` and
  `OnGestureEnded` write it.

The focused bar isn't stored: it's the gesture's bar, else the hovered one
(`GetFocusedBar`). It's highlighted, raised, and nudged.

Combat leaves config mode for good. `PLAYER_REGEN_DISABLED` fires just before
lockdown, so hiding can still drop a dragged bar (snap and all) and lock.

## Gestures

Interactions with a lifetime are gestures. A gesture is made when it starts,
follows the clock with `Update`, and finishes itself however it ends with
`Finish`, which calls `OnGestureEnded`. It reaches the shell only through
`MarkDirty`, `ShowFeedback` and `OnGestureEnded`. It never makes frames or
registers callbacks, and `Finish` cancels its timers, so it's garbage once the
shell drops it.

- A drag starts on left mouse down, with targets from `GetDragTargets` and
  lines from `AlignmentGrid`, read fresh. It ends on mouse up, hiding, combat
  or a bar list change, and every one drops the bar with its snap (there's no
  cancel). Nudges are dropped while it's going.
- A nudge starts on the first nudge key while a bar is hovered and nothing
  else is going. Arrow keys and the movement bindings step a pixel, ten with
  shift, and repeat while held. It holds the keys until a second passes
  without a step, since nudging moves the bar out from under the cursor. A
  drag replaces it, and so does cycling.

Everything else is a one shot action on the shell: toggling shown, stepping
opacity, opening a menu, and cycling. Cycling (shift and the wheel) moves
hover to the next bar under the cursor. The focused bar is raised, so its
drag frame ends up under the mouse, and ordinary enter and leave keep hover
there; it needs no lifetime of its own.

## Keys and escape

The input handler decides what every key means, so the shell and gestures
never see raw keys. A nudge key (an arrow key or a movement binding) is
`HoldNudge`, and its key up `ReleaseNudge`. Escape is `CloseTopLayer`. Unused
keys pass through to the game. Key ups always pass through, or the game could
miss one for a key it saw go down and keep moving.

Escape closes the bar menu opened last, and with none open, config mode
(`CloseTopLayer`). Config mode does this itself, rather than through the game
menu's escape handling: that would run our code inside Blizzard's, and on
classic it can't close a menu before the dialog (`CloseSpecialWindows` hides
every special frame at once). So neither the menus nor the dialog are special
frames. Escape mid drag drops the bar, as locking does.

## Bar snapshots

Read from the bar:

- `bar`, and `left`, `bottom`, `width`, `height`: its rect in pixels from the
  screen's bottom left, so bars at different scales line up. A bar just made
  or shown can have no rect for a frame or two; the snapshot keeps its last
  one (zeros until the first, which paint nothing), and the refresh retries
  for half a second. There's no `IsRectValid` check: `GetRect` lays out
  anything pending, so it'd report a rect `GetRect` resolves.
- `shown`, `strata`, `level`: draw order.
- `host`: the snapshot of the bar it's docked to, from `Frame:GetDockHost`
  (attached and saved both), so what's drawn as docked is what placement and
  linked opacity treat as docked. Once a drag has moved, the dragged bar has
  no host.

Copied from the state: `focused`, `selected`, `feedbackText`, `preview`,
`dragged` (moved, so the guides show where it lands and the caption clears).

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

The shell makes the snapshots fresh with `CreateAll` whenever it shows or the
bar list changes, and drops them on hide. `CreateAll` sorts them by bar id,
the stable order `Build` needs, and works out short names across all of them,
as each has to differ from every other bar's. Only the shell and
`BarSnapshots` write them.

## Groups and outlines

- Docking counts every bar, shown or hidden, since a hidden host still moves
  its group.
- Outlines merge only between bars that are both shown or both hidden, so a
  hidden bar splits a shown group where it sits.
- Highlighted bars merge apart from the rest of their group.
- A selected bar gets its own whole outline.
- Of two bars, the later draws their seam, so snapshots are sorted by bar id
  to keep that stable.

Looks: loose bars get a thin border, groups a pixel heavier, highlighted bars
another pixel in white, the selected bar gold. Anchors are tinted. Hidden
bars are dashed and gray, sit below every shown bar, and only an anchor is
filled. Each view keeps its own looks; `Style` holds only the draw order the
views share.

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

With Sticky Bars off, or the skip modifier (alt, unless rebound) held, nothing
snaps. A click that doesn't move the bar puts back its placement, since
`StopMovingOrSizing` re-anchors it either way. A bar leaves its group on its
first real move, so clicking a docked bar doesn't split it for a frame.

## The alignment grid

What's drawn is what snaps: the drawn grid and a drag both get their lines
from `AlignmentGrid`, with `Addon:GetScreenPixelSize()`. The screen's center
and edges always snap, so the drawn grid shows them in the center line color,
and the spacing lines in the normal one (Edit Mode's colors). The right and
top edges are drawn a pixel in, since a line fills the pixel after it, and a
spacing line on an edge or the center isn't drawn twice.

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
- A frame declared in XML loads before its parent, and children follow a
  parent's strata and level changes. So each frame sets its own strata and
  level in its `OnLoad`, and nothing changes a parent's after.
- Everything is worked out in whole screen pixels and only turned into ui
  units when placed. Crisp textures (`Addon:CreateCrispTexture`) turn off
  pixel snapping and round to pixels themselves, which XML can't do on every
  client.
- Dashes are one tiled texture per edge run, `textures/dash.tga` (8x8, 4
  pixels on, 4 off), with texture coords set from the run's length in screen
  pixels, so the pattern repeats every 8 pixels at any ui scale. Blizzard
  ships no dashed texture to reuse.

## Left out on purpose

- A layer between config mode and `Frame`, or a bars service: in WoW the bar
  is the frame, and `Frame` was written for this.
- A separate state module: the state is one table with one writer.
- Looks as data, or a derive step from snapshots to looks: `Render` reads
  fine as code.
- Diffing or partial refreshes: a full refresh is cheap.
- A module split out before it's pure with logic worth keeping apart, or
  before a feature needs an owner nothing has.

## Runtime cost

Config mode costs nothing until the first unlock, and never runs in a fight.
What matters is anything added to the always loaded core, garbage while config
mode is open (collection hitches), and texture counts, since textures can't be
freed before a reload. So frames and textures are pooled and reused, scratch
tables are wiped rather than made per refresh, and paints make no closures or
tables. A refresh runs only on a change, and a drag refreshes once, on its
first real move; after that it solves only when the cursor or the skip
modifier changes.

To measure, before the first unlock, while unlocked, and after locking plus a
`collectgarbage()`:

```
/run UpdateAddOnMemoryUsage() print(GetAddOnMemoryUsage('Dominos_Config'))
```
