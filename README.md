![Maintained](https://img.shields.io/badge/Maintained%3F-yes-green.svg)
![WoW Classic](https://img.shields.io/badge/WoW%20Classic-TBC%20%7C%20SoD%20%7C%20Forever-9cf.svg)
![License](https://img.shields.io/badge/license-MIT-green.svg)
![CurseForge Downloads](https://img.shields.io/curseforge/dt/1445436)

### Download from the official [CurseForge website](https://www.curseforge.com/wow/addons/gearscoretbcclassic)

---

## Fork Notice & Credits

This addon is a **community-maintained fork** of **GearScoreClassic**, originally created by **gk646** and released under the **MIT License**.

The original project appears to be no longer actively maintained.
This fork exists to keep the addon functional and updated, adding **The Burning Crusade Classic (TBC)** support and maintenance fixes, while preserving the original behavior and philosophy of the addon.

The original README content has been adapted where necessary for clarity and accuracy.

---

## GearScoreTBCClassic+

**GearScoreTBCClassic+ is an addon for World of Warcraft Classic (TBC / Season of Discovery) and WoW Forever.**  
It calculates and displays a Gear Score (GS) for your character and for other characters you inspect or hover over.

![CharacterFrame](pictures/GearScoreClassic+.png)

---

## Purpose

GearScoreTBCClassic+ provides a general metric representing the overall quality of a player's gear.

The Gear Score (GS) is calculated based on multiple attributes of each equipped item, including item level, item quality and slot-based modifiers.  
It is intended as a **quick comparative metric**, not as a replacement for detailed gear analysis.

---

## Calculation

The Gear Score uses the same formula as **TacoTip** (AcidBomb's multi-version build), so both addons show the same number:

1. **Item Level, Quality and Slot Modifier**  
   Each item's score is derived from its item level and rarity, then adjusted by a modifier depending on the equipment slot (e.g. head, chest, weapon).  
   Different slots have different weights to reflect their relative importance.

2. **Hunters**  
   For hunters, melee weapons count less and the ranged weapon counts more. Item tooltips can also show a separate HunterScore line.

3. **Average Item Level**  
   Average of the item levels of the equipped items (shirt and tabard excluded).

Enchants and gems do **not** change the score. The optional detailed tooltip shows whether an item is missing an enchant or gems.

---

## Features

- **Gear Score (GS)** displayed for your character and inspected characters
- **Average Item Level (iLvl)** calculation and display
- **Character Frame & Inspect Frame integration**
- **Colored Gear Score**, using item quality colours (grey, white, green, blue, purple, orange) like TacoTip
- Optional detailed item tooltip breakdown (enchant, gems, item level, upgrade/loss), disabled by default
- Works on Classic Era / Season of Discovery, TBC Anniversary and WoW Forever
- Account-wide settings in the WoW Options menu

---

## Usage

Simply install the addon and log into the game.

Gear Score and average item level will automatically appear in:
- The character frame
- The inspect frame
- Tooltip hover information (where applicable)

Open the WoW Options menu and select **GearScoreTBCClassic** to enable the detailed item tooltip breakdown.
When disabled, item tooltips display only the total GearScore.

Use `/gs` to unlock and move the GearScore displays. Use `/gs lock` to save their positions or `/gs reset` to restore the defaults.

---

## License

This project is licensed under the **MIT License**.

Original work © 2024 **gk646**  
Fork maintenance and updates © 2026 **Community contributors**
