# Hotplate

A World of Warcraft: Forever addon that recolors enemy nameplate health bars by who has aggro, so you can see at a glance which mobs are safe and which need attention.

## Colors

One set of colors. When you're not tanking (dps / healer), the same colors are used with the meaning reversed: green is still "good", red is still "bad".

| Color | When tanking | When not tanking |
| --- | --- | --- |
| Green | You're holding it | A tank (or your pet) has it |
| Orange (flashing) | You're about to lose it | You're about to pull it off the tank |
| Dark green | Another tank has it | (unused) |
| Red | A non-tank has it (healer, dps, pet) | It's on you or another non-tank |

This always follows your role/spec, so tank and dps characters each get the right view. Other players count as tanks when their group role is Tank (or they're the raid's Main Tank). Mobs that aren't fighting you or your group keep Blizzard's normal color.

## Install

Copy the `Hotplate` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

Then restart the game.

## Options

Open with `/hplate` or **Esc > Options > AddOns > Hotplate**:

- Enable, and flash warning colors
- The 5 colors (color picker)
- Warning threat % (default 90%)
- Preview colors on visible nameplates

### Chat commands

| Command | Effect |
| --- | --- |
| `/hplate` | Open options |
| `/hplate help` | List commands |
| `/hplate test` | Preview colors for 10 seconds |
| `/hplate status` | Show detected tanks and current colors |
| `/hplate threshold 90` | Set the warning threat % (100 = game's warning only) |
| `/hplate color <name> r g b` | Set a color (0–1) |
| `/hplate on` / `off` | Enable / disable |
| `/hplate reset` | Restore defaults |

## How it works (and its limits)

WoW: Forever uses Midnight's addon restrictions ("secret values"). Inside instances, addons can't reliably read who a mob is targeting or, in some cases, threat percentages. Hotplate therefore relies on `UnitThreatSituation`, which stays readable and reports who the mob is actually attacking:

- `3` securely tanking · `2` tanking but about to lose it · `1` not tanking but above the tank · `0` on the threat table

The warning % uses `UnitDetailedThreatSituation` where the game exposes it. Where it's hidden, the warning falls back to the game's own status flag; the options panel shows which one is in effect.

Hotplate recolors Blizzard's default nameplates. Nameplate replacement addons (Plater, Kui, etc.) draw their own bars, so the colors won't show with them.

## License

MIT
