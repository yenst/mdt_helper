# MDTHelper project audit

**1 January 2027 · Retail · Working tree based on `b62daed` · Follow-up checks with MDT 6.3.39 and EllesmereUI 10.2.9**

**Verdict** — Ready for an in-game test build. The biggest remaining risk is route content. Five of eight starter routes fall short with the installed MDT data. The helper now reports the deficit. The original eight exports remain byte-for-byte unchanged.

The review covered the addon in TOC order, route and settings writes, compatibility with installed addons, map and guide interactions, combat events, group sharing, localization, packaging and the release workflow. The initial review used MDT 6.3.35 and EllesmereUI 10.0.7. Follow-up tests used a local retail MDTHelper preview. Test databases were disposable. The player's saved routes and settings were left intact.

[Interactive layout preview](preview.html) · [Player guide](../../README.md) · [Starter route results](#starter-routes) · [In-game verification](#in-game-verification)

## Findings in priority order

| Impact | Finding | Outcome |
| --- | --- | --- |
| High, rare | Selecting MDT's **New Preset** placeholder during starter import could cause its next normalization to rebuild the dungeon's entire preset list. | **Fixed in the importer.** A real selection stays selected. A selected placeholder recovers to a real entry. Running MDT's own normalization in a fixture retained the personal route, starter and placeholder. |
| High | Six enemies referenced in the shipped exports no longer resolve. One additional route is short even with all references present. | **Open content issue.** Added a warning to the guide, map-only view and `/mdth status`, plus a repeatable comparison with MDT. Replace the affected exports only with reviewed routes for the current mapping. |
| High | Resets, delayed planner loading, closing MDT or reordering pulls could lose progress or leave a retry frozen. | **Fixed in tests.** Run state belongs to the instance and key. Edits follow the same pull table through reordering. New presets restart the checklist and keep the live forces baseline. |
| High | Browsing another dungeon could redirect Share or Copy. A stale map click could affect another preset or miss entries in a list with gaps. | **Fixed in tests.** Use the active guide for export, reject stale edits, check the selected pull and handle linked enemies on the correct floor. |
| Medium | Every party dungeon could start a route load, including during leveling. A late keystone start could miss activation. | **Fixed in tests.** Default to Mythic and Mythic+. Recheck on key insertion and difficulty changes. Role filters preserve a run while the guide is hidden. |
| Medium | Legacy letters and small controls obscured actions. Long names and narrow titles competed with other text. Settings mixed unrelated actions. | **Changed.** Added a launcher, consistent icons, clearer state indicators and four settings pages. See the measurements below. |
| Medium | Repeated map rendering and nameplate polling did work even with no visible change. | **Reduced.** Pan by scrolling, reuse map content and drive plate updates from events. Live client timings remain unmeasured. |
| Medium | The release checks could miss broken media or missing modules. | **Changed.** Verify the extracted test ZIP and its generated textures on pull requests, main and version tags. Publishing remains a separate tag-only job. |

## Player flow

These screenshots were captured in Quod from this review's Lua frame traces and local textures. They show UI units, example data and approximate fonts. WoW supplies creature portraits, dungeon art and native controls in game. The screenshots do not establish client rendering or combat compatibility.

### 1. Find the addon and its controls — improved

The original guide had seven 16 × 16 controls. Minimize, previous and next lacked hover help. The first enemy name extended 40 UI units into the percentage area. At minimum map width, the full title exceeded its available space.

![Baseline guide, reserved name and percentage areas, narrow map title and settings measurements](before.png)

The new launcher reuses the purple map pin from `MDTHelper.tga`. Left-click toggles the map and right-click opens settings. The AddOn Compartment works without broker libraries. When the loaded libraries support a minimap button it starts visible next to MDT and can be hidden with `/mdth minimap`.

The icon approach follows the local `bestedxp/tools/icons.lua`, `EZSim/tools/icons.py` and `dancouncil/tools/build-icons.py` projects. [The generator](../../scripts/generate_icons.lua) draws 22 white 64 × 64 TGA textures with transparency. WoW tints them at runtime. No additional artwork library is required.

![Each of the 22 glyphs at a larger inspection size and a 15 pixel control size](icons.png)

### 2. Choose a route and check forces — needs route updates

MDTHelper reads modern MDT's [route API](https://github.com/Nnoggie/MythicDungeonTools/blob/master/Core/Bootstrap.lua) and rendered sidebar, with a legacy path for older clients. It uses the complete sidebar totals and boss flag even where the portrait list is capped. The warning appears once, including in minimized and map-only modes. It clears when actual forces reach the requirement or the key completes. An unknown total or an empty route does not trigger a deficit.

#### Starter routes

[The audit tool](../../scripts/audit_routes.py) decoded all eight bundled MDT2 exports, loaded the local dungeon definitions and called MDT's own `SidebarModel.PullItems`. It compared each pull with the helper on each floor and independently tallied the matching map positions. The totals below use MDT's normal requirement for this data snapshot.

| Starter | Pulls | Planned / required | Coverage | Short by | Missing enemy references |
| --- | ---: | ---: | ---: | ---: | --- |
| Murder Row | 16 | 663 / 655 | 101.2% | 0 | None |
| Altar of Fangs | 12 | 813 / 817 | 99.5% | **4** | Pull 6, High Evolutionist (enemy 3, clone 2) |
| [Den of Nalorakk](https://keystone.guru/route/den-of-nalorakk/r9yP5t2/skandar-tank-den-of-nalorakk-season-2-10-to-15/4) | 16 | 720 / 729 | 98.8% | **9** | Pulls 1 and 2, Earthwhisper Tender (enemy 2, clones 4 and 7) |
| [The Blinding Vale](https://keystone.guru/route/the-blinding-vale/oXwdXdU/skandar-tank-blinding-vale-season-2-10-to-15/2) | 14 | 658 / 686 | 95.9% | **28** | None. The planned enemies themselves add up to 658. |
| Voidscar Arena | 13 | 738 / 738 | 100.0% | 0 | None |
| Ruby Life Pools | 11 | 546 / 551 | 99.1% | **5** | Pull 2, Flashfrost Chillweaver (enemy 4, clone 7) |
| King's Rest | 17 | 617 / 608 | 101.5% | 0 | None |
| [Temple of Sethraliss](https://keystone.guru/route/temple-of-sethraliss/TNN97kq/skandar-tank-temple-of-sethraliss-10-to-15/3) | 17 | 685 / 687 | 99.7% | **2** | Pull 2, Barbed Krolusk (enemy 2, clone 14). Pull 7, Faithless Subjugator (enemy 11, clone 7). |

**116 pulls, 892 references, 886 matching positions, 6 missing, 0 duplicates and 0 helper discrepancies.** The linked community routes also flag newer dungeon mappings. Matching counts do not prove that the path is practical. The highest priority is The Blinding Vale, followed by Den of Nalorakk. Verify the routes with a tank and current MDT data before replacing them. Do not silently overwrite personal copies.

The relevant behavior is in the installed MDT `Modules/Presets.lua`. Its normalization can replace a list with an invalid current preset and removes references to missing clones. The fixes in [BundledRoutes.lua](../../MDTHelper/BundledRoutes.lua) preserve real selections and distinguish original exports by UID from copies that inherited a seed marker. During a test with one unavailable dungeon, retries decoded the seven available exports once each.

### 3. Follow pulls and use the map — improved, live check pending

![Guide with warning, compact map titles, launcher and options entry points](guide.png)

- **Readability.** Eight 20 × 20 header targets with 15-unit glyphs and tooltips fit in the original 240-unit guide. The name now ends four units before the percentage column in both English and Simplified Chinese traces. At 150 units the map header shows `2/5`. At 300 it can show `Route - Pull 2 / 5`. A 40-unit list keeps the active row in view.
- **Progress.** [Core.lua](../../MDTHelper/Core.lua) handles delayed starts, retries, zone changes and completed keys. Mixed pulls wait for both forces and encounter completion. Positive-force minibosses can progress without a separate boss event. A completed 150/150 route now displays 100% without a false +33.3% bonus. Out-of-order kills remain ambiguous because the guide observes totals.
- **Editing.** A matching press and release on a mob is required. Dragging, disabled edits and changed presets are excluded. [MapPopout.lua](../../MDTHelper/MapPopout.lua) preserves manual zoom and pan through edits. The map shows the currently rendered modern floor. Select other floors in MDT, then close the planner. Legacy floors have buttons.
- **Full Route.** One map follows the selected pack, keeps the other pulls marked and zooms out for spread-out packs. Pull numbers stay between 12 and 20 UI units as you zoom. Right-clicking **Reset view** fits every planned marker on the floor. An empty or off-floor pull also gives a floor overview. Left-clicking the control or changing pulls restores automatic framing.
- **Late markers.** Modern MDT sometimes finishes the pull list before its map. When planned enemies are missing, the helper checks for their buttons up to four more times over 1.5 seconds. Full Route also checks once for late off-route enemies when all pulls are present. New positions on the same floor trigger a refresh that preserves pull progress. Changing the preset, floor or map panel cancels stale checks.
- **Performance.** In the instrumented map fixture, 50 pan steps and 100 forced progress redraws added zero outline draws or portrait assignments. Fifty more redraws in full-route view added zero outline draws. A 100-pull minimized compact route reused two rows. Live frame rate still needs measurement.
- **Sharing.** Modern copy uses the public export function for an unambiguous UID. Leader imports validate shape, group source and dungeon, then recheck the sender after deferred loading. Group links wait for transfer completion. The [WoW chat API](https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_APIDocumentationGenerated/ChatInfoDocumentation.lua) exposes a messaging restriction state. The helper checks it before sending and before posting the link. Copy stays available locally.

### 4. Configure the guide and EllesmereUI — optional integration working in fixtures

![Mock native settings showing all four pages and the Filters tab in English and Simplified Chinese](settings.png)

[Settings.lua](../../MDTHelper/Settings.lua) defines up to 28 controls across Guide, Map, Tracking and Filters. The busiest layout was checked with all optional controls present in both locales. A client with a native forces line omits the redundant tooltip switch. Opening a page no longer rounds and writes back saved slider values. Combat defers opening the options panel.

**Automatic display.** The independent implementation of the behavior proposed in [PR #2](https://github.com/yenst/mdt_helper/pull/2) checks [dungeon difficulty](https://warcraft.wiki.gg/wiki/DifficultyID) and the active keystone. The role switches use the [assigned role](https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_APIDocumentationGenerated/UnitDocumentation.lua) first, then [specialization](https://github.com/Gethe/wow-ui-source/blob/live/Interface/AddOns/Blizzard_APIDocumentationGenerated/SpecializationInfoDocumentation.lua). All three roles start enabled. The guide remains available while the role is unknown. A filtered role pauses the guide. Resuming the same key restores progress, accounts for missed forces and respects manual map changes. Repeated roster events leave manual previews alone. Use `/mdth status` to see which filter applies.

[Ellesmere.lua](../../MDTHelper/Ellesmere.lua) uses the [EllesmereUI plugin API](https://github.com/EllesmereGaming/EllesmereUI/blob/main/PLUGINS_API.md) for searchable pages and independent Unlock Mode movers. The [skinning API](https://github.com/EllesmereGaming/EllesmereUI/blob/main/SKINNING_API.md) provides the palette, font and shadow when third-party skinning is enabled. Both panels read the same preferences. The native panel remains accessible through `/mdth settings` even if EUI's options are disabled. The EUI shortcut is `/mdth eui`.

- **Unlock Mode.** A 30, −15 offset was preserved while changing guide scale from 150% to 200%. Reset and discard use the addon's position handlers. The guide and map have separate saved anchors.
- **DataBars.** Use **Broker Plugin → Plugin → MDTHelper** to show the current pull. The broker and minimap launcher use the libraries already supplied by MDT. No edits to EUI are needed.
- **Nameplates.** [ForcesOverlay.lua](../../MDTHelper/ForcesOverlay.lua) anchors to the base plate when EUI hides the Blizzard health bar. Use **Tracking → Nameplate Gap** for enlarged click areas. Target and mouseover changes no longer rescan all plates. Protected percentage strings go straight to the client formatter.
- **Accessibility.** Underlines, checks, the crown and written warnings supplement color. Keyboard bindings cover previous and next. Other controls still rely on mouse interaction. The 20-unit targets and 10-unit text may be small at reduced guide scale. Very long names rely on hover for the full text.

### 5. Package and distribute — local checks passing

The baseline had 56 passing cases across three suites. The updated extracted ZIP passed **150 checks across nine suites**. It contains 10 Lua modules, 22 control textures, the existing map pin, the TOC and bindings, totaling **35 files**. The report, preview, tests and generators stay outside the addon.

| Suite | Passing checks | Suite | Passing checks | Suite | Passing checks |
| --- | ---: | --- | ---: | --- | ---: |
| MDT compatibility | 51 | Auto-advance | 20 | Runtime events | 30 |
| Guide and map | 22 | Settings and EUI | 11 | Nameplates | 8 |
| Media and translations | 4 | Locale scenarios | 3 | Launcher | 1 |

The release script also rejected eight intentionally invalid package or output conditions, including missing files, stale media and accidental overwrites. Separate smoke checks used local MDT normalization and color handling, EUI registration, search and mover code, and the broker libraries with mocked game frames. The 159 literal UI keys have Simplified Chinese translations with matching formatting and color tokens. Modern enemy names still depend on MDT's exposed data. See [enemy name localization issue #1](https://github.com/yenst/mdt_helper/issues/1).

Run the checks from the project root with Python 3, `lua5.1` and `luac5.1`. Route checks additionally need Python `cbor2` and a trusted local MDT folder because the script executes its Lua files.

```sh
python3 scripts/package_release.py --check
python3 scripts/audit_routes.py "/path/to/Interface/AddOns/MythicDungeonTools"
python3 scripts/audit_routes.py "/path/to/Interface/AddOns/MythicDungeonTools" --ui enUS
python3 scripts/audit_routes.py "/path/to/Interface/AddOns/MythicDungeonTools" --strict
```

The separate [UI check](../../scripts/audit_ui.lua) walked **6,960 combinations** of 116 pulls, five layouts, four sizes (150 × 150, 240 × 360, 300 × 300 and 800 × 240) and three locales (`enUS`, `zhCN`, `deDE`). It used actual MDT positions and placeholder map textures. Each locale passed 103,720 planned marker position checks. The 13,816 markers required in view stayed clear of the edges and zoom controls. The check also fit the entire route 64 times per locale and verified that resetting restored the original framing. Repeated draws with unchanged data did no new outline work. Run the command with each locale to repeat the checks.

The comparison succeeds when the helper matches MDT. Strict mode currently returns **1** because of the five short starters and six missing references. This check is separate from CI, which has no installed game data. The [release workflow](../../.github/workflows/release.yml) validates a local-style archive before a tagged BigWigs build.

## In-game verification

1. **Loading and display.** Start with MDT UI enabled, then test it disabled. Check one compartment entry, one optional minimap button, tooltip placement, the narrow map, long names, Chinese fonts and both combined compact modes at low and high UI scale.
2. **Real key.** Test entry, a retry without leaving, a reload mid-pull, a combined pack, an encounter plus trash and a completed key. Check protected values, taint warnings, actual frame cost and nameplates while in combat.
3. **Map and presets.** Use a disposable route. Try Full Route on Murder Row at 240 × 360 and 560 × 240. Check that the same map follows each pull as you advance and retreat, including a boss near the map edge. Right-click **Reset view** to fit the floor and left-click to follow the pull again. Change floors, edit linked mobs, move pulls, switch presets and preview another dungeon. Verify no edits after a drag or with editing disabled. Confirm saved position and size after a reload.
4. **EllesmereUI.** Test standalone, plugin only and third-party skin enabled. Search each page, change accent and fonts, save and discard both movers, and verify DataBars plus custom nameplate widths.
5. **Two clients.** Share a large route, verify its link opens, round-trip a copied export and check that non-leader traffic is ignored. Compare ordinary sharing with MDT Live. Repeated leader messages on the same prefix can create additional copies.
6. **Filters.** Enter a Normal or Heroic dungeon. Check that the guide stays hidden, `/mdth status` explains why and a manual map preview still works. Enable **Include Non-Mythic Dungeons** and check both settings panels. In Mythic, disable and re-enable your role after selecting a pull. Check that the pull and map state survive. Try starting a key without leaving the dungeon.

The audit used a local build based on 10.1.1. See the [10.2.0 release notes](https://github.com/yenst/mdt_helper/releases/tag/v10.2.0) for the changes following this review.
