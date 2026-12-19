<p align="center"><img src=".github/icon.png" width="128" alt="HealerWatch icon"></p>

# HealerWatch

A small WoW Forever addon for tanks and anyone else who pulls. It shows your healer's mana and distance, and tells you at a glance whether to keep going:

- **Red stop sign** when the healer is low on mana, drinking, eating, using Cannibalize, too far away, dead or offline.
- **Flashing red beams** for 5 seconds, with a warning sound, when the healer's mana, drinking, death or going offline turns the sign red, when the healer starts drinking, eating or using Cannibalize (even if the sign was already red), or when it is already red as you log in, reload or start watching a new healer. Going out of range turns the sign red without the flash: the game hides range from addons, so the addon cannot see that change.
- **Green check** when mana and range are both fine, with a flash and a ready-check sound when it turns green. Because range is hidden, the sound plays when the healer's mana is ready again even if they are still too far; the sign stays red until they are back in range.

After the healer drops below the low mark (50% by default), the sign stays red until they have drunk back up to the ready mark (80% by default).

## Install

With [WowUp](https://wowup.io): select your WoW Forever installation, choose **Get Addons**, then **Install from URL**, and paste this repository's address.

By hand: download the zip from the latest release and extract the `HealerWatch` folder into `_forever_\Interface\AddOns`.

## Finding the healer

1. The player you picked: target them and type `/hw set` (`/hw clear` to undo).
2. Whoever has the Healer group role.
3. If nobody has a role, the only group member who is a priest, druid, shaman or paladin.

## Commands

| Command | What it does |
| --- | --- |
| `/hw` | List the commands and current settings |
| `/hw test` | Preview red, then green |
| `/hw set`, `/hw clear` | Watch your current target, or go back to automatic |
| `/hw low 50` | Mana % below which the stop sign shows |
| `/hw ready 80` | Mana % the healer must get back to before it turns green |
| `/hw range 40` | Yards that count as far |
| `/hw scale 1.5` | Size of the whole window |
| `/hw sign 1.5` | Size of the sign only |
| `/hw lock`, `/hw unlock` | Lock in place (clicks pass through) or allow dragging |
| `/hw drink` | Toggle the stop sign while the healer is drinking, eating or using Cannibalize |
| `/hw flash` | Toggle the red flash and its warning sound when the sign turns red |
| `/hw buffs` | List the healer's buffs and channel, marking the ones that turn the sign red |
| `/hw sound` | Toggle the sounds for red and green |
| `/hw reset` | Back to defaults |

## Limits

In combat inside instances the game hides other players' exact mana and range from addons. The sign still switches between red and green there, but:

- distance shows as "In range" or "TOO FAR" (about 40 yards) instead of exact yards, and `/hw range` has no effect;
- the red and green flashes, the sounds and the wait-until-ready rule only work while the game lets the addon read the numbers. If the sign is red when a fight ends, the red flash starts then, after every fight;
- the drinking, eating and Cannibalize warning only works while the game lets the addon see the healer's buffs (all three are out of combat, so this is normally the case).

In a raid it watches the first healer it finds.

## Releasing

Set `## Version` in `HealerWatch/HealerWatch.toc`, add a matching `## x.y.z` section to `CHANGELOG.md`, then push a tag such as `v1.0.1`. The release workflow builds the zip and `release.json` that WowUp reads.

`python tools/build.py --install` copies the addon into the local WoW Forever AddOns folder.

`python tools/make_signs.py` redraws the stop and check signs (needs Pillow).

The icon is drawn in `tools/logo.svg`. `python tools/make_logo.py` rebuilds the README image, the social preview and the in-game `logo.tga` from it (needs Pillow, and Edge or Chrome).
