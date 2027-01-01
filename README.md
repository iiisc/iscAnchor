# iscAnchor

Links UI elements into groups that move together at fixed offsets. Works on ElvUI's elements and on
Blizzard's Edit Mode frames, also side by side. The two keep separate links, so an ElvUI element can't
be linked to a Blizzard frame.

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

These frames are missing from Edit Mode, and get a box there too: error messages, target of target,
focus target, loot rolls, alerts, zone objectives, totems and ticket status. They link and drag like
the others, but don't respond to the arrow keys. Right-click one to reset it. (The idea and the list
come from Better Blizzard Edit Mode by Heavy C Dev.)

Good to know:

- Blizzard frames that ElvUI positions, such as chat and the minimap, don't get the link panel or a
  box. Link those in Toggle Anchors instead.
- Outside Edit Mode, frames linked to the party frames stay where they would be with a full party.
- Links belong to the Edit Mode layout they were made in, and are copied when you create a new layout
  from it. They are not part of Blizzard's layout export string.
- **Save** and **Revert All Changes** in Edit Mode cover link changes too. Closing Edit Mode without
  saving keeps them, unless you also changed something in Edit Mode itself and discard that.
- Frames can't be moved in combat. If Blizzard moves one then, its group catches up when combat ends.
