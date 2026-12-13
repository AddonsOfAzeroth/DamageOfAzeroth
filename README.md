# Damage of Azeroth

A damage meter with fight history and statistics for WoW Forever, by DinX.
Works on its own, and matches Casters of Azeroth, Roads of Azeroth and Scrum of Azeroth when they are loaded.

## What it does

- **Meter**: damage, DPS, healing or HPS for this fight or all fights. Click the title for the next view, the time for this fight / all fights. Hover for *Statistics* and *Reset*.
- **Fight history**: every fight is saved when it ends (solo, party or raid), with your spells and everyone's share.
- **Statistics** (`/doa`): your fights with average and best DPS, the DPS curve of one fight, the trend of your last 30 fights, your spells or the group's share.
- **For the bestiary** (Azeroth Markets): each fight also keeps the level and type of the enemy, every NPC you targeted (name, level, type, died), whether your first target died, your lowest and last health, whether you died and the XP the fight gave. Other players' names are never kept.
- **For the analysis afterwards**: per fight also your mana (start, lowest, end and every second), the seconds of rest since the previous fight, your Intellect, Spirit, regen and bonus healing, the mana cost and the target unit of each cast, casts that were broken off, your group by unit (class, level, role, health and mana every second, seconds with aggro, deaths) and every other kind Blizzard's meter offers (damage taken, absorbs, dispels, ...), with any extra numbers it gives per spell (such as overhealing). Other players are kept by unit (party1...), not by name.
- **UI scale**: follows the one UI scale of all Addons of Azeroth, like ElvUI's: the slider "UI scale (all Addons of Azeroth)" in Casters of Azeroth (General, 60%-150%); without Casters, the same choice on this add-on's own settings page. Windows stay where they are when the scale changes.

## Commands

- `/doa`: statistics
- `/doa meter`: meter on or off
- `/doa unlock` / `/doa lock`: move the frames
- `/azeroth unlock` / `/azeroth lock`: without Casters of Azeroth, unlock or lock the frames of all Addons of Azeroth at once (the unlock above does the same then). Not in combat, not saved: after `/reload` everything is locked again. With Casters loaded, Casters' own lock applies, and `/azeroth unlock` unlocks that one.
- `/doa check`: what this client allows

## Rules it keeps

Display only. The numbers come from Blizzard's own damage meter (`C_DamageMeter`). The combat log is not used. Hidden numbers in combat go straight to the bars and are never calculated with.

---

# Damage of Azeroth (Nederlands)

Een damage meter met gevechtsgeschiedenis en statistieken voor WoW Forever, door DinX.

- **Meter**: schade, DPS, healing of HPS, voor dit gevecht of alle gevechten.
- **Geschiedenis**: elk gevecht wordt bewaard (solo, groep of raid), met je spells en ieders aandeel.
- **Statistieken** (`/doa`): gemiddelde en beste DPS, de DPS-curve van een gevecht, het verloop van je laatste 30 gevechten.
- **Voor het bestiarium** (Azeroth Markets): per gevecht ook het level en soort van de vijand, elke NPC die je als doel had (naam, level, soort, gestorven), of je eerste doel stierf, je laagste en laatste health, of je stierf en de XP van het gevecht. Namen van andere spelers worden nooit bewaard.
- **Voor de analyse achteraf**: per gevecht ook je mana (begin, laagste, einde en elke seconde), de rust sinds het vorige gevecht, je Intellect, Spirit, regen en bonus healing, de manakost en het doelwit van elke cast, afgebroken casts, je groep per unit (class, level, rol, health en mana per seconde, seconden met aggro, doden) en elk ander soort uit Blizzards meter (damage taken, absorbs, dispels, ...), met de extra getallen die hij per spell geeft (zoals overhealing).

Alleen weergave. De cijfers komen uit Blizzards eigen damage meter; de combat log wordt niet gebruikt.
