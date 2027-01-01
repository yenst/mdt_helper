# MDTHelper

Keep your [Mythic Dungeon Tools](https://www.curseforge.com/wow/addons/mythic-dungeon-tools) route in sight during a Mythic+ run. MDTHelper shows your current pull, the mobs in it, your enemy forces and a separate map.

## Start a run

Install **Mythic Dungeon Tools** and keep its **MDT - UI** addon enabled on modern versions. Pick a route in MDT and enter the dungeon. Older dungeons may require **MDT Legacy**.

The guide opens automatically in **Mythic and Mythic+** for all roles. Open `/mdth settings` and choose **Filters** to include other dungeon difficulties or turn off Tank, Healer or DPS independently. The guide uses your assigned group role first, then your specialization. Switching roles preserves your place in the same run.

Look for the purple map pin in the AddOn Compartment or on the minimap. Left-click to toggle the map, including a preview outside a dungeon. Right-click for settings. You can hide the minimap pin with `/mdth minimap`. The minimap button uses LibDataBroker and LibDBIcon when available.

**Check your forces before starting the key.** An amber warning shows how many forces the planned route lacks. Hover to see the totals. Some community starter routes fall short with updated MDT dungeon data. Review the route in MDT and plan additional enemies if needed.

## Follow the pulls

- The current pull expands to show enemy names, quantities and portraits. Hover for details. The percentage at the right shows the planned cumulative progress.
- The forces bar tracks actual progress. Gold shows forces earned this combat. Between fights, the optional signed difference compares your progress with the completed pulls.
- Auto-Advance defaults to the full planned forces for each pull. Extra forces carry forward across combined packs. Boss pulls also wait for an encounter completion. Adjust **Tracking → Pull Accuracy** to allow a margin.
- If you go off route, click play or pause to toggle tracking and use the arrows to select the right pull. Resume there to count new gains. Total forces cannot tell which individual enemies died.
- Bind **Next Pull** and **Previous Pull** under **Key Bindings → MDT Helper**. Use **Compact Mode** for portrait rows, **Minimized Mode** for the current and next pull or **Map Only** to hide the list and keep tracking.
- Drag either window to move it. Resize the guide at its bottom edge and the map at its bottom corner. Right-click the map title to open settings.

## Explore or edit the map

**Full Route** follows the selected pull on a single map. Nearby pulls stay numbered and outlined as you advance. Hover over dimmed enemies to see them clearly. In current-pull view, the eye toggles nearby mobs.

Scroll to zoom and drag empty map space to pan. In Full Route, right-click **Reset view** to see all pulls on this floor. Left-click it or change pulls to follow the current pack again. With modern MDT, change floors in the planner and close it to refresh the map.

**Map clicks edit your selected MDT route when editing is enabled.** Left-click to move a mob into your current pull or right-click to remove it. Linked enemies on that floor move together. For a read-only map, disable **Map → Edit MDT Pulls on Map**. Locking a window only prevents moving and resizing.

## Share and import

Left-click the share icon to send your route to the group. Right-click it to open the export string for copying. **Tracking → Auto-Import Leader Routes** accepts routes from your group leader by default. This can add and select a route in MDT even when the overlay is hidden. During a run, the route must match the dungeon.

MDTHelper adds up to eight community starter routes once. A starter is selected on entry only if your selected preset has no routed enemies. **Tracking → Import Bundled Routes** restores missing starters after deletion or an MDT reset.

## Optional EllesmereUI support

Use `/mdth eui` for the **Guide**, **Map**, **Tracking** and **Filters** pages. Move both windows independently in **Unlock Mode**. MDTHelper can follow EUI's third-party window skin and display the current pull in a **DataBars → Broker Plugin** block. Adjust **Tracking → Nameplate Gap** if your custom nameplates have larger click areas.

`/mdth settings` always opens the WoW settings panel. Both panels share the same preferences. Settings requests made in combat open when combat ends.

## Commands

| Command | Action |
| --- | --- |
| `/mdth` | Toggle the overlay |
| `/mdth settings` or `/mdth eui` | Open WoW settings or the optional EUI panel |
| `/mdth minimap` | Toggle the minimap button |
| `/mdth map` or `/mdth maponly` | Toggle the map window or map-only layout |
| `/mdth min` or `/mdth compact` | Toggle the two-pull layout or compact rows |
| `/mdth next` or `/mdth prev` | Step through pulls |
| `/mdth lock` | Lock or unlock the windows |
| `/mdth pos` | Reset guide position, size and scale |
| `/mdth reset` | Reset guide progress |
| `/mdth share` or `/mdth copy` | Send the route or show its export string |
| `/mdth autoimport` | Toggle leader route imports |
| `/mdth status` | Show active filters hiding the guide, progress and known shortfalls |

MDTHelper includes English and Simplified Chinese controls. Other locales use English fallback. Enemy and dungeon names depend on MDT's data.
