# Unsealed Paladin

WoW Forever addon. The active seal is a colored crescent that drains over its duration. The number above it is your Unsealed Wrath charges (0–3). With no seal active, the entire display disappears, even when unlocked.

When Judgement is off cooldown, both edges glow in the active seal's colours. The halo matches the seal and the bright rim uses its highlight colour. The glow ignores the global cooldown, target, range, and mana.

## Preview

Judgement ready. The numbers above the crescents are example Echo counts. Crusader and Martyrdom have no Echo, so they stay at 0.

![Eight seals glowing in their own colours, with example Echo counts](docs/judgement-ready.png)

Judgement on cooldown. The border glow is off, while the seal timer and Echo count remain.

![The same eight seals with the Judgement border glow off](docs/judgement-cooldown.png)

## Download

[Download the latest UnsealedPaladin.zip](https://github.com/gerhardOpperman/UnsealedPaladin/releases/latest/download/UnsealedPaladin.zip)

This is the game copy: crescent, seal tracker, and texture. It does not include the test or art tools.

## Install

1. Unzip the download. You should get one `UnsealedPaladin` folder.
2. Copy that folder into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Restart the game.
4. On the character screen, enable Unsealed Paladin. If it is marked out of date, also enable Load out of date AddOns.

## Commands

- `/up` locks or unlocks dragging
- `/up scale 1.2` resizes the crescent (0.5 to 3)
- `/up reset` centers it
- `/up test` previews your active seal (or Command if none is active) with 3 charges. The Judgement outline alternates on and off every 2 seconds. Run it again to exit.
- `/up status` shows the seal, Echo and Judgement report with all text selected. Press **Ctrl+C** to copy, then **Esc** to close. WoW does not allow addons to copy automatically.

`/unsealed` and `/unsealedpaladin` run the same commands.

Paladin only. The crescent color follows the seal you have active. The number uses the color of the seal stored by Unsealed Wrath, and it pulses at 3.

In combat the crescent keeps the last known seal deadline. Only a successful player seal cast restarts it. The addon checks the actual buff again when combat ends. A dispel may not be visible to the timer until then.

WoW draws the player's Echo count in combat. Changing targets or swapping seals alone does not spend the stored Echo. If the client cannot display stacks, `?` means unavailable, not zero. After a mid-fight reload, leave combat once to initialize the Echo display and recast if the seal timer is missing.
