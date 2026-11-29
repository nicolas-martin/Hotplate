# TankPlates

A World of Warcraft: Forever addon that recolors enemy nameplate health bars by who has aggro, so you can see at a glance which mobs are safe and which need attention.

## Colors

**When you're tanking**

| Color | Meaning |
| --- | --- |
| Green | You're holding it |
| Orange (flashing) | You're about to lose it |
| Dark green | Another tank has it |
| Red | A non-tank has it (healer, dps, pet) |

**When you're not tanking (dps / healer)**

| Color | Meaning |
| --- | --- |
| Green | A tank (or your pet) has it |
| Orange (flashing) | You're about to pull it off the tank |
| Red | It's attacking you |
| Purple | It's on another non-tank |

Mobs that aren't fighting you or your group keep Blizzard's normal color. By default the color set follows your role/spec, so tank and dps characters each get the right view.

## Install

Copy the `TankPlates` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

Then restart the game.

## Options

Open with `/tplates` or **Esc > Options > AddOns > TankPlates**:

- Enable, and flash warning colors
- Which colors to use: follow my role, always tank, always non-tank
- All 8 colors (color picker)
- Warning threshold (50–100%)
- Extra tanks by name (players with the Tank role or Main Tank are detected automatically)
- Preview colors on visible nameplates

### Chat commands

| Command | Effect |
| --- | --- |
| `/tplates` | Open options |
| `/tplates help` | List commands |
| `/tplates test` | Preview colors for 10 seconds |
| `/tplates status` | Show detected tanks and current colors |
| `/tplates mode auto\|tank\|dps` | Choose color set |
| `/tplates threshold 85` | Set the warning threshold |
| `/tplates addtank Name` / `removetank Name` | Manual tank list |
| `/tplates color <name> r g b` | Set a color (0–1) |
| `/tplates on` / `off` | Enable / disable |
| `/tplates reset` | Restore defaults |

## How it works (and its limits)

WoW: Forever uses Midnight's addon restrictions ("secret values"). Inside instances, addons can't reliably read who a mob is targeting or, in some cases, threat percentages. TankPlates therefore relies on `UnitThreatSituation`, which stays readable and reports who the mob is actually attacking:

- `3` securely tanking · `2` tanking but about to lose it · `1` not tanking but above the tank · `0` on the threat table

The percentage threshold uses `UnitDetailedThreatSituation` where the game exposes it. Where it's hidden, the warning falls back to the game's own status flag; the options panel shows which one is in effect.

TankPlates recolors Blizzard's default nameplates. Nameplate replacement addons (Plater, Kui, etc.) draw their own bars, so the colors won't show with them.

## License

MIT
