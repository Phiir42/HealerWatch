# Changelog

## 1.3.4

- `/hw buffs` marks a Cannibalize channel as counting. It listed the channel but left off the "counts" mark, although the stop sign already turned red for it.

## 1.3.3

- The red flash and warning sound go off when the healer starts drinking, eating or using Cannibalize, even if the sign was already red for low mana. Before, a healer who sat down because they were low never set it off.
- The red flash goes off after every fight in which the healer ends up low, not only the first. Before, once it had gone off, it stayed quiet until the addon had seen the sign green again, which a healer who stayed below the ready mark between pulls never showed.

## 1.3.2

- The red flash is just the red beams around the sign now, without the red box over the window, and it plays the raid warning sound when it starts. `/hw flash` turns off both.
- The green flash and the ready-check sound now work when the game hides the healer's range. They need the addon to see the sign turn green, which it never could with range hidden, so it now counts hidden range as fine. The game still hides the green check while the healer is too far, but the sound can play then, as soon as their mana is ready.
- For the same reason, the red flash can go off again each time the healer runs low. Before, with range hidden, it went off once and then never again.
- `/hw sound` turns off both sounds.

## 1.3.1

- The red flash also goes off when the sign is already red as you log in, `/reload` or start watching a new healer. Before, a sign that started red never flashed, since it had not changed from green.

## 1.3.0

- Whenever the sign turns from green to red because of low mana, drinking, death or going offline, the whole window flashes red for 5 seconds. `/hw flash` turns it off, and `/hw test` shows it.
- Going out of range turns the sign red without the flash: the game hides range from addons, so the addon cannot see that change.
- In combat inside instances the game also hides mana, so a drop in it cannot start the flash during the fight. If the sign is still red when the fight ends, the flash starts then.

## 1.2.2

- The stop sign now shows below 50% mana by default instead of 30%. If you have played with an earlier version, your saved setting stays as it was: type `/hw low 50` to change it.

## 1.2.1

- Cannibalize is caught while the healer is channelling it, not only when it shows as a buff.
- `/hw buffs` lists the healer's buffs and what they are channelling, and marks the ones that count, to help check what the game shows.

## 1.2.0

- The stop sign also shows while the healer is eating (EATING) or using the Undead racial Cannibalize (CANNIBALIZING), not just drinking. `/hw drink` turns all three off.

## 1.1.0

- The stop sign shows while the healer is drinking, with the word DRINKING under their mana, so you wait for them to finish before pulling. `/hw drink` turns this off.
- `/hw sign 1.5` sets the size of the sign on its own, without changing the text. `/hw scale` still sizes the whole window.

## 1.0.3

- The check mark sits in the middle of the green sign. It was centred by its outline, which left it looking low; it is now centred by its weight.

## 1.0.2

- The word STOP sits in the middle of the stop sign. It is now part of the sign's picture instead of game text laid over it, so it no longer shifts with the game's font. The check mark is centred on the green sign the same way.

## 1.0.1

- HealerWatch has its own icon in the addon list: a mana drop with a healer's cross.

## 1.0.0

- First release: shows your healer's mana and distance, with a red stop sign when they are low on mana, far away, dead or offline, and a green check (with a flash and a sound) when you are good to go.
- Finds the healer by group role, or by class when nobody has a role. `/hw set` watches your current target instead.
