# TankPlates

A World of Warcraft: Forever addon that recolors enemy nameplate health bars by who has aggro, so you can see at a glance which mobs are safe and which need attention.

## Colors

One set of colors. When you're not tanking (dps / healer), the same colors are used with the meaning reversed: green is still "good", red is still "bad".

| Color | When tanking | When not tanking |
| --- | --- | --- |
| Green | You're holding it | A tank (or your pet) has it |
| Yellow | Someone is gaining on you (caution %) | You're getting close to pulling it (caution %) |
| Orange (flashing) | You're about to lose it | You're about to pull it off the tank |
| Dark green | Another tank has it | (unused) |
| Red | A non-tank has it (healer, dps, pet) | It's on you or another non-tank |

This always follows your role/spec, so tank and dps characters each get the right view. Other players count as tanks when their group role is Tank (or they're the raid's Main Tank). Mobs that aren't fighting you or your group keep Blizzard's normal color.

## Install

Copy the `TankPlates` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

Then restart the game.

## Options

Open with `/tplates` or **Esc > Options > AddOns > TankPlates**:

- Enable, and flash warning colors
- The 5 colors (color picker)
- Two threat % steps: caution / yellow (default 70%) and warning / orange (default 90%)
- Preview colors on visible nameplates

### Chat commands

| Command | Effect |
| --- | --- |
| `/tplates` | Open options |
| `/tplates help` | List commands |
| `/tplates test` | Preview colors for 10 seconds |
| `/tplates status` | Show detected tanks and current colors |
| `/tplates caution 70` | Set the yellow caution step (100 = off) |
| `/tplates threshold 90` | Set the orange warning step |
| `/tplates color <name> r g b` | Set a color (0–1) |
| `/tplates on` / `off` | Enable / disable |
| `/tplates reset` | Restore defaults |

## How it works (and its limits)

WoW: Forever uses Midnight's addon restrictions ("secret values"). Inside instances, addons can't reliably read who a mob is targeting or, in some cases, threat percentages. TankPlates therefore relies on `UnitThreatSituation`, which stays readable and reports who the mob is actually attacking:

- `3` securely tanking · `2` tanking but about to lose it · `1` not tanking but above the tank · `0` on the threat table

The percentage steps use `UnitDetailedThreatSituation` where the game exposes it. Where it's hidden, the yellow step can't show and the orange warning falls back to the game's own status flag; the options panel shows which one is in effect.

TankPlates recolors Blizzard's default nameplates. Nameplate replacement addons (Plater, Kui, etc.) draw their own bars, so the colors won't show with them.

## License

MIT
