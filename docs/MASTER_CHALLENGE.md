# The MASTER challenge

**This page spoils it.** Stop here if you would rather meet her on the stage.

## Fantina

Hearthome's Gym Leader, Sinnoh's contest star, has come to Johto for the MASTER circuit. She enters your **first MASTER contest, whichever category you pick**, with her Misdreavus, and she is good. Lose or withdraw and she is back next time, in any category, as many times as it takes. The **first MASTER win against her ends her run for that save**: she does not enter again, in any category, and she has something for you.

| | |
|---|---|
| ![Fantina at the mark on the Blackthorn stage: "Entry No. 3! FANTINA"](master_stage.png) | !["You were marvelous."](master_gift.png) |
| !["A little gift from home."](master_gift_2.png) | !["Got a DUSK STONE!"](master_gift_3.png) |

After that win she finds you in the lobby, says her piece, hands over **one DUSK STONE**, and walks out through the door. If your bag is full she keeps it: make room and come back to any contest lobby. It is one stone per save, not one per category or per Pokémon. Quest exhibitions that do not record results do not count.

Saves from before this challenge existed start it on their next MASTER contest.

## The Dusk Stone

Use it from the bag like any evolution stone:

- **MURKROW → HONCHKROW**
- **MISDREAVUS → MISMAGIUS**

It runs the normal evolution animation and is consumed only when the evolution completes. An Everstone prevents it. The stone works on either species, so one stone means choosing one Pokémon.

The evolution screen's text pages advance on their own after a moment, without waiting for a button. That is how gen1recomp's Gen 2 evolution animation works for every stone, the Fire Stone included; the Dusk Stone goes through exactly the same path.

## Honchkrow and Mismagius

Since 0.37.84 this mod adds no species of its own. Honchkrow and Mismagius come from **Expanded Species**, the one shared copy every mod uses, with its stats, Pokédex entries, art and moves. The Dusk Stone evolves into those. Without Expanded Species it uses WoobleDex's Honchkrow and Mismagius if WoobleDex is installed; with neither, the stone does nothing and is kept.

Earlier versions carried their own copies (`KC_HONCHKROW` and `KC_MISMAGIUS`). **If you own one from an earlier version**, it becomes Expanded Species' Honchkrow or Mismagius the next time you load, in the same slot, with its nickname, level, moves, held item, mail and contest wins. Until Expanded Species is installed, the mod keeps it safely in a protected store inside the save and says so in MODS ERRS; add Expanded Species and relaunch, and it comes back.

The stone is `KC_DUSK_STONE`. Because the mod can add items to a save, it is marked as affecting link compatibility.

## The switch

| Option | Default | Effect |
|---|---|---|
| Dusk Stone reward | On | Award the stone for the first MASTER win against her. Turning it off before that win completes the challenge without a stone. |

**If you remove the mod entirely**, nothing of it runs, and the engine's own save check takes over: any Pokémon whose species the game no longer knows is set aside in the save's orphan list, with a report on load saying how many. They are not deleted. Reinstall the mod and the engine puts them back on its next load, into the PC boxes rather than the party (if every box is full they wait). The Dusk Stone item is set aside and returned the same way, to the bag or the PC. Do not trade an evolved one to a game that never had the mod.

## Credits

Fantina's overworld walker was commissioned from **Blaklyte** and is the same sheet Indigo Plateau Conference uses, in her approved colours. Honchkrow's and Mismagius's art is Expanded Species' and is credited there. The save protection adapts **Expanded Species** by Mister Miracle under the MIT licence. Full detail in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md).
