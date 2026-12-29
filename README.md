# buffy

An Ashita v4 addon for FFXI that shows buffs and distances beside the party list, with a window for changing how they look. It is based on [PartyBuffs](https://github.com/ThornyFFXI/MiscAshita4) by Thorny.

## Install

Put these files in `<Ashita>\addons\buffy\`, so that `buffy.lua` is directly inside that folder. Then, in game:

```
/addon unload partybuffs
/addon load buffy
```

To load it every time you play, add `/addon load buffy` to your startup script.

## Customize

Type `/buffy` to open the settings window. **Preview a full party** shows a pretend party, so you can set things up while solo. Drag the blue boxes to move things.

| Tab | What you can change |
|---|---|
| Buffs | Icon size, spacing, position, which way the icons grow, and whether your own buffs show |
| Distance | Position, font, size, color and outline, and whether the numbers follow the icons or stay in a column |
| Alliance | Alliance buffs and distances (both off at first), with their own size and position |
| Filters | Buffs to hide, and buffs to show first |

Settings are saved for each character. **Reset look and position** keeps your filters.

## Alliance buffs are guesses

The game only tells you the buffs of your own party. For the rest of the alliance, buffy watches for Haste, Refresh, Protect, Shell and Phalanx being cast and starts a timer. The icons are dimmed to show that they are guesses:

- Anything cast before you were in range, or before buffy was loaded, is missed.
- An icon can stay up after the buff is gone. Buffs you cast yourself are the most reliable, because the game tells you when they wear off.

## Commands

| Command | Description |
|---|---|
| `/buffy` | Open or close the settings window |
| `/buffy self` | Show or hide your own buffs |
| `/buffy distance` | Show or hide party distances |
| `/buffy hide add <buff>` | Never show a buff. Use `remove` to undo |
| `/buffy hide default` | Replace your hidden list with a preset of unimportant buffs |
| `/buffy first add <buff>` | Show a buff ahead of the others. Use `remove` to undo |
| `/buffy reset` | Reset sizes, positions and fonts |

## Tests

With buffy installed in Ashita, run `python tests/run_tests.py`. The tests run the addon against a fake game, so they do not need FFXI open.
