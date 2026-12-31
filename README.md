# iscAnchor

Links UI elements into groups that move together at fixed offsets. Works on ElvUI's elements when
ElvUI is loaded, and on Blizzard's Edit Mode frames when it isn't. The two keep separate links.

Hovering an element shows its group in green and the element it is anchored to in blue.

## With ElvUI

In Toggle Anchors (`/moveui`):

- **Link:** click an element, press **Link To**, then click the element to anchor it to. Esc cancels.
- **Move the group:** drag or nudge any element in it.
- **Move one element:** hold **Alt** while dragging. Its offsets are recalculated.
- **Unlink:** click an element and press **Unlink**. On the group's root this is **Unlink All**.
- **Reset:** resetting an element also unlinks it. Resetting all anchors removes every link.

In the options (`/iscanchor`): set anchor points and exact offsets, align an element with its parent,
set the gap between them, nudge from a preview, and select or unlink any current link.

Links are saved in the ElvUI profile and included when it is exported.

## With Blizzard's Edit Mode

Open Edit Mode (Esc > Edit Mode) and click a frame. The link panel opens beside Blizzard's settings
box.

- **Link:** press **Link To**, then click the frame to anchor it to. Or pick it under **Anchor To**.
- **Move the group:** drag any frame in it, or use the arrow keys.
- **Move one frame:** hold **Alt** while dragging or pressing an arrow key. Its offsets are
  recalculated.
- **Offsets, gap, alignment:** set them in the panel. Hold Shift on **-** and **+** for steps of 10.
- **Unlink:** press **Unlink**. On the group's root this is **Unlink All**.
- **Reset To Default Position** also unlinks the frame.

Good to know:

- Links belong to the Edit Mode layout they were made in, and are copied when you create a new layout
  from it. They are not part of Blizzard's layout export string.
- If you discard unsaved changes in Edit Mode, link changes made after the first of them go too.
- Frames can't be moved in combat. If Blizzard moves one then, its group catches up when combat ends.
