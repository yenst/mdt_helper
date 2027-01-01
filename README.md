# MDTHelper

Follow a [Mythic Dungeon Tools](https://www.curseforge.com/wow/addons/mythic-dungeon-tools) route in a retail World of Warcraft dungeon. The guide keeps the current pull in view, tracks enemy forces and shows the planned enemies on a separate map.

[Download the latest release](https://github.com/yenst/mdt_helper/releases/latest) · [Release notes](RELEASE_NOTES.md) · [Project audit](assets/audit/README.md) · [Icon sheet](assets/audit/icons.png) · [Local interactive preview](assets/audit/preview.html)

![Offline guide and map header preview with an example 28-force deficit](assets/audit/guide.png)

The preview uses the addon's textures and positions recorded from Lua tests. Letters stand in for creature portraits. Open `assets/audit/preview.html` from a local checkout to compare layouts.

## Get started

1. Install **Mythic Dungeon Tools**. With MDT 6.2 or later, keep **Mythic Dungeon Tools (MDT) - UI** enabled. Older dungeons may also need **MDT Legacy**.
2. Download the `MDTHelper-v<version>.zip` asset from [GitHub Releases](https://github.com/yenst/mdt_helper/releases). Extract the whole `MDTHelper` folder, including `Media`, into `World of Warcraft/_retail_/Interface/AddOns/`. The TOC should be at `AddOns/MDTHelper/MDTHelper.toc`. Restart WoW after adding files or textures.
3. Pick a route in MDT. The guide opens automatically in **Mythic and Mythic+** dungeons. For other difficulties, enable **Filters → Include Non-Mythic Dungeons** in `/mdth settings`. Left-click the purple map pin for a manual preview, even if a filter hides the guide. Right-click for settings. Both clicks open settings when the overlay is disabled.
4. Check the planned total before starting the key. An amber warning gives the exact number of missing forces when MDTHelper can calculate a deficit. Hover for planned and required totals. Check the route in MDT and plan additional enemies if needed.

The pin is in the WoW AddOn Compartment. The movable minimap button is available when LibDataBroker and LibDBIcon are loaded. Hide just the minimap button with `/mdth minimap`.

## Read the guide

- **Current pull** shows mob names, portraits, quantities and the planned cumulative percentage. Hover for the full name and force contribution. A crown marks a boss, a check marks a completed pull and an orange border flags a partially cleared pull.
- **Forces** shows the actual count and percentage. The gold value is what you earned this combat, already included in the total. Outside combat, the signed difference compares actual forces with completed pulls when Efficiency Tracker is enabled.
- **Auto-Advance** starts at 100% of each planned pull. Extra forces carry into the next pull. Boss pulls also need an encounter completion. Enemy forces cannot identify individual kills or reconstruct an arbitrary order. If you skip packs, pause tracking, use the arrows to select the right pull and resume there. Resuming counts new gains from that point.
- **Layout** lets you drag the guide, resize its bottom edge and scroll the list. Compact Mode collapses the active pull. Minimized Mode keeps just the current and next pulls. Use both for a two-row guide. Map Only hides the guide while tracking continues.

### Header controls

Hover any icon for its action. The guide has four controls on each side of the pull count.

| Control | Action |
| --- | --- |
| Share | Left-click to send the route to your group. Right-click for a selected export string you can copy. |
| Folded map | Open or close the map. |
| Play or pause | Toggle automatic advancement. Play means tracking is active. |
| Pin | Choose a dungeon or return to automatic detection. |
| Sliders | Open MDTHelper settings. A request made in combat waits until combat ends. |
| Up or down chevron | Minimize or expand the guide. |
| Left and right arrows | Move to the previous or next pull. You can also bind both under **Key Bindings → MDT Helper**. |

### Map and route edits

**Full Route** follows the selected pull on one map. Each pull on the floor stays numbered and outlined. The map zooms out for spread-out packs and shows the floor overview if the selected pull has no enemies there. Hover over dimmed enemies to see them clearly. In current-pull view, use the eye to show nearby enemies.

Drag empty map space to pan and use the wheel to zoom. In Full Route, right-click **Reset view** to see every planned pull on this floor at once. Left-click **Reset view** or select another pull to resume following the route.

Drag the title to move the window or right-click it for settings. With modern MDT, select the floor in MDT and close its planner to refresh the map. Legacy maps also have floor buttons.

**Map edits change the MDT preset directly.** With **Map → Edit MDT Pulls on Map** enabled, left-click a mob to add it to the current pull or right-click to remove it. Adding moves it out of other pulls. Linked enemies on the same floor move together. Disable editing for a read-only map. Lock Windows protects position and size only.

## Settings and EllesmereUI

`/mdth settings` always opens the WoW settings panel. **Guide** contains visibility, layout, opacity and scale. **Map** contains display, editing, size and reset controls. **Tracking** contains advancement, nameplates and imports. **Filters** controls when the guide, map and forces overlays appear automatically. [Preview all four pages](assets/audit/settings.png).

- **Include Non-Mythic Dungeons** adds Normal, Heroic, Timewalking and other dungeon difficulties. Raids and scenarios stay excluded.
- **Show as Tank**, **Show as Healer** and **Show as DPS** start enabled. MDTHelper checks your assigned group role first and falls back to your specialization. The guide stays available if neither is known.
- Changes take effect immediately. Switching to a filtered role hides the guide. Returning to an enabled role during the same run restores your pull and catches up on enemy forces. A key reset starts fresh.

With [EllesmereUI](https://github.com/EllesmereGaming/EllesmereUI) installed, `/mdth eui` and the settings buttons open the MDTHelper plugin when available. They fall back to WoW settings. Both panels use the same `MDTHelperDB` preferences.

- Use **Unlock Mode** to place the guide and map independently. Changing guide scale preserves its saved anchor offset.
- The optional **Blizzard Skins+ → Window Skins → Third-Party Addons** integration follows EUI colors and fonts. The guide works with the skin disabled.
- In **DataBars**, add a **Broker Plugin** block and pick **MDTHelper** under **Plugin** to display the pull count when LibDataBroker is available.
- On EUI nameplates, use **Tracking → Forces Position** and **Nameplate Gap** if the clickable plate extends beyond the visible bar. Positive values push the text out. Negative values bring it closer. WoW controls its own native forces tooltip line where available.

## Routes and sharing

- MDTHelper adds up to eight community starter routes to MDT once. It selects a starter on entry only if the selected preset has no routed enemies. Deleting a starter leaves it deleted. **Tracking → Import Bundled Routes** restores missing starters while preserving real selections. If MDT has its empty *New Preset* placeholder selected, the importer recovers a real selection.
- **Five starters fall below the required total in MDT 6.3.39.** See the [per-dungeon numbers](assets/audit/README.md#starter-routes). A complete count alone cannot guarantee a good path or a successful key.
- Leader auto-import is enabled by default, independently of overlay visibility. Turn it off under **Tracking** or with `/mdth autoimport` to avoid automatic imports. A valid leader route can be added and selected in MDT. During a run it must match the dungeon. Modern imports create a separate copy.
- Modern exports use `!~MDT2~`. Older installations use MDT's legacy methods. Sharing and copying use the active dungeon guide when the planner is browsing another dungeon. If WoW restricts chat, you can still copy locally and share again later.

## Commands

`/mdthelper` also works in place of `/mdth`.

| Command | Effect |
| --- | --- |
| `/mdth` or `/mdth toggle` | Enable or disable the overlay. |
| `/mdth settings` or `/mdth config` | Open WoW settings. |
| `/mdth eui` | Open the EUI plugin when available. |
| `/mdth minimap` | Show or hide the minimap pin. |
| `/mdth lock` | Lock or unlock moving and resizing both windows. |
| `/mdth min` or `/mdth compact` | Toggle the two-pull view or the single-row current pull. |
| `/mdth map` or `/mdth maponly` | Toggle the map window or the map-only layout. |
| `/mdth next` or `/mdth prev` | Advance or go back one pull. |
| `/mdth reset` | Reset guide progress. The dungeon's actual forces remain unchanged. |
| `/mdth pos` | Reset guide position, height and scale. |
| `/mdth share` or `/mdth copy` | Send to the group or show the export string. |
| `/mdth autoimport` | Toggle automatic leader imports. |
| `/mdth status` | Show overlay state, any filter hiding the guide, pull progress and known shortfalls. |

## Development

From the repository root, use Python 3 and Lua 5.1 with `luac5.1`.

```sh
python3 scripts/package_release.py --check
```

This regenerates the 22 glyphs in a temporary directory, compares them byte for byte, validates the TOC, bindings, textures and archive, then runs the Lua suites against the extracted ZIP. To intentionally change the icons, edit `scripts/generate_icons.lua` and run `lua5.1 scripts/generate_icons.lua`. The generated TGAs ship with the addon.

To compare the bundled exports with a **trusted** local copy of MDT, install the optional Python `cbor2` module and run the following command. The audit loads local MDT Lua files and builds disposable presets. Add `--strict` to fail on missing enemies, duplicates or short routes. A discrepancy between MDT and MDTHelper always fails.

```sh
python3 scripts/audit_routes.py "/path/to/Interface/AddOns/MythicDungeonTools"
python3 scripts/audit_routes.py "/path/to/Interface/AddOns/MythicDungeonTools" --ui enUS
```

The optional `--ui` pass walks each pull in five layouts and four sizes with mocked WoW frames. It checks marker and number positions, framing of the selected pack, and the full-floor fit. Use `--ui zhCN` to exercise translated controls or `--ui deDE` for fallback.

Before publishing, complete the [in-game checks](assets/audit/README.md#in-game-verification), update `## Version` in the TOC and write the player-facing changes in [RELEASE_NOTES.md](RELEASE_NOTES.md). The [older release notes](docs/releases/) and [nameplate investigation](docs/NAMEPLATE_NOTES.md) are kept under `docs/`.

Run `python3 scripts/package_release.py` to create `dist/MDTHelper.<version>.zip`. The script creates `dist/` on the first build and preserves existing archives. Use `--output /path/to/preview.zip` for a separate test build. ZIPs, local backups and build directories are ignored by Git.

The GitHub workflow verifies pull requests and pushes to main. A matching version tag triggers the BigWigs release job, which publishes the addon and release notes to GitHub and CurseForge.

### Translation

English is the fallback language. Edit the Simplified Chinese values in `MDTHelper/Locales.lua`, keeping the English keys, formatting tokens and color escapes intact. Dungeon and enemy names depend on the data supplied by MDT. Some modern MDT enemy names remain in English. Community route titles keep their original wording.
