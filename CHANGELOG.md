# Changelog

## 1.3.1 - 2026-12-23
- WoW Forever 1.60.2 support: the TOC also lists interface 16002, so the addon is not flagged out of date.

## 1.3.0 - 2026-12-17
- Added WoW Forever (1.60.x) support.
- Tooltips use `TooltipDataProcessor` on clients without the legacy `OnTooltipSetUnit`/`OnTooltipSetItem` scripts.
- Item APIs use `C_Item` when available.
- GearScore now matches TacoTip (the multi-engine TacoTip build, including WoW Forever):
  - Epic items below item level 100 use GearScoreLite's dedicated formula (higher scores for Classic-era epics).
  - Bracket size: Classic Era and Forever 200, TBC 400.
  - Solid colour per bracket (Trash, Common, Uncommon, Superior, Epic, Legendary, Artifact); item scores are coloured too.
  - Average item level is the average of the equipped items (empty slots no longer count as 0).
  - Hunters: melee weapons are weighted ×0.3164 only while a ranged weapon is equipped; thrown weapons count ×5.3224; a HunterScore line is shown in item tooltips.
  - Enchants and gems no longer add to the score. The detailed tooltip still shows missing enchants and gems.
- Fixed Lua errors from protected ("secret") values on newer clients such as Forever.
- Fixed the GearScore display being hidden behind the character and inspect models.
- Forever: the display sits above the weapon slots by default, on a dark strip for readability.
- Fixed the inspect GearScore display not being attached to the inspect window (it is now created when the inspect UI loads).
- Options checkbox falls back to `UICheckButtonTemplate` on clients without the legacy template.

## 1.2.0 - 2026-07-18
- Added item tooltip GearScore comparison against equipped gear.
- Added enchant and gem GearScore breakdowns, including missing bonus values.
- Added an account-wide option to show the detailed item tooltip breakdown; it is disabled by default.
- Added support for two-handed weapon average item level calculation.
- Added a compact GearScore and item level display to character and inspect frames.
- Added sponsor guild highlighting in unit tooltips and friendly nameplates.
- Added configurable sponsor recruitment text.
- Fixed tooltip errors when comparing rings and trinkets.

## 1.1.0 - 2026-03-24
- Added movable GearScore display on the character and inspect panels.
- Type `/gs` to toggle unlock mode, drag the display to reposition, then `/gs` again to lock.
- Also supports `/gs unlock`, `/gs lock`, and `/gs reset` to restore the default position.
- Position is saved per-character and persists across sessions.

## 1.0.1 - 2026-03-02
- Replaced the legacy split formula (`<= ilvl 120` vs `> ilvl 120`) with one linear formula table for all item levels.
- Removed the hard ilvl 120 breakpoint so score progression is simpler and easier to reason about.
- Fixed a score regression for items above item level 120 by making the split GearScore formula continuous at the threshold.
- This resolves cases where high-tier TBC upgrades (for example Magtheridon and Prince Malchezaar weapons/wands) could show lower GS than lower-ilvl dungeon or Karazhan items.
- Kept legacy slot weights and formula slopes intact while removing the ilvl 120 score drop.
