# mod-transmog-plus

Slot-based transmogrification module for [AzerothCore](https://github.com/azerothcore/azerothcore-wotlk).
Appearances are stored per slot (not per item), so your look stays when you swap gear.

## Features

- Slot-based transmog -- appearances stay on the equipment slot when you swap gear.
- Account-wide collection -- any appearance unlocked by one character is available account-wide.
- Appearances unlock when you equip an item.
- Option to hide individual armor slots (helm, shoulders, chest, etc.).


## Optional Addon (WIP)

This module includes a WoW 3.3.5a client addon in the `addon/` directory. It provides a
visual transmog interface with 3D item preview. If the addon is not installed, the standard
gossip menu is used as a fallback.

![Addon UI](docs/addon_preview.png)

## Installation

1. Place the module under the `modules/` folder of your AzerothCore source directory.
2. Re-run CMake and build.
3. Copy `conf/mod_transmog_plus.conf.dist` to `mod_transmog_plus.conf` and adjust as needed.
4. Import the SQL files manually, or let AzerothCore auto-import them on next server start.
5. Spawn the Transmog NPC in-game: `.npc add 190012`

Addon installation (optional): copy the `addon/Transmog/` folder to your client's
`Interface/AddOns/` directory.

## Configuration

All prices, quality restrictions, type rules, and requirement ignores are configurable in
`mod_transmog_plus.conf`. See the distributed config file for details.

## Known Limitations

- **Hidden appearance**: When a slot is hidden, its character-sheet icon turns invisible
  instead of showing a special icon. This happens because a fake item entry number is used
  to represent the hidden state, which is necessary for proper equipment refresh.
- **Set bonus counter**: Transmogging an item that belongs to an equipment set causes the
  client to show an incorrect set count (e.g. 5/6 instead of 6/6). The set bonus still
  functions correctly -- this is a display-only issue in the character sheet.

## Credits

- [flekz-games](https://github.com/flekz-games) for [cmangos-transmog](https://github.com/flekz-games/cmangos-transmog)
- [malinmr](https://github.com/malinmr) for porting the addon to AzerothCore

## License

GNU Affero General Public License v3 -- see `LICENSE`.

## AaH fork additions (Norrik343/mod-transmog-plus-aah)

Changes in this fork, all off or identical to upstream unless configured:

- **Witness to Glory** (`Transmog.WitnessSpell`, `Transmog.Witness.BindOnEquip`, `Transmog.Witness.WorldBosses`): boss loot is collected for characters that know the named spell (used by the Azeroth at Home Paragon module).
- **Quest choice rewards** (`Transmog.QuestChoices.Enable`, `Transmog.QuestChoices.Backlog`): every choice reward of a completed quest is collected, with a once-per-character backlog.
- **Addon (T1, T1.1, T1.2):** a Sets tab (item sets with at least one collected piece, built from the item data and split into versions by the word in front of the piece names (Sanctified, Savage, Valorous) and Heroic, counted per slot; hover lists collected and missing pieces; click puts the collected pieces the character can use on the preview), rarity check boxes, a search box (item name or ID; set name, piece name or piece ID), the Collected bar above the character preview, and a fix for the "Appearance not collected" tooltip line disappearing on bag and character tooltips. The Sets tab needs this fork's server side (`GetSets` addon request); the other addon changes work with upstream servers too.
- **Transmog store (S1)** (`Transmog.Store.Enable`, `Transmog.Store.PointsTable`): a Store page in the transmog window (page tabs down the right edge: Collection, Sets, Store) with Weapons, Armor, Ensembles and Rewards sections, bought with account-wide transmog points. Entries in the world tables `mod_transmog_plus_store` and `mod_transmog_plus_store_item` (read at startup); points earned are read from another module's table (`account`, `earned`; Azeroth at Home: mod-paragon-aah's `paragon_transmog_points`), points spent are kept in `mod_transmog_plus_store_spent`. A purchase unlocks the appearances for the whole account. Ensemble items (spell 343015, script `spell_transmog_ensemble`) unlock their store entry when used; several entries can share one Ensemble item, which then unlocks all of them (S2). Entries whose pieces only the other faction can use (item race masks) are hidden from a character and can't be bought by it (S2). S3: new looks can ship their own art: display rows with `new` in `client_rows.json` (models, textures, icons named directly) and the art files in `data/client/assets/` with their game paths (e.g. `assets/Item/ObjectComponents/Head/…`), which the Azeroth at Home patch builder puts into the patch; that folder is game art and is kept out of git (`.gitignore`). Test content: `mod_transmog_plus_aah_store_s3_content.sql` (Eternal Judgment, Eternal Tier 2 Paladin, in the Ensembles section). S2.1: Rewards is its own page of the window (page tabs Collection / Sets / Rewards / Store) with Weapons / Armor tabs (a reward with a weapon piece goes under Weapons); Miscellaneous chest pieces can be applied to robes and the other way round. Client rows for new items (Item.dbc, ItemDisplayInfo.dbc) are listed in `data/client/client_rows.json` for the Azeroth at Home patch builder. Content: `data/sql/world/mod_transmog_plus_aah_store_s2_content.sql` (S2, replaces the S1 test content: the six capital city guard sets from stock textures, Miscellaneous armor, faction-bound, all unlocked by Ensemble item 900000, mod-paragon-aah's P22 reward; two stock weapons for testing purchases). S5: **variants** — column `parent` in `mod_transmog_plus_store` names the main entry a colour or tier variant belongs to; the list shows main entries only (with "+N options"), Options (or a double-click) lists a main entry's variants, and a variant can be bought once its main entry is owned, on the Rewards page too. The Rewards page has a button per Paragon reward level (All, P4, P22 …). Content in `mod_transmog_plus_aah_store_041_s5.sql`: Tier 11 and Tier 20 as the P40 / P76 rewards (Ensemble items 900002 / 900003), the Battle for Stromgarde sets as the P94 reward (900004; one main entry per faction and armor type, other colours and tiers as variants), Crown of Eternal Winter in Armor. S6: store tabs in the order Armor, Ensembles, Weapons; Ensembles and Weapons open on a page of categories (the ten classes, then plate, mail, leather, cloth, Miscellaneous and All; one per weapon type plus Shields & Off-hands) and Back returns to it; the server sends each entry's weapon type in the armor type field (100 + weapon subclass, 150 for shields and off-hands); the page tabs use art cut from the window's own border (`assets/page_tab_active.blp`, `page_tab_inactive.blp`); Battle for Stromgarde names use Tier 1, 2 and 3 (`mod_transmog_plus_aah_store_048_s6.sql`). S7: 23 Tier 11 and Tier 20 colors as variants of their sets on the Rewards page (`mod_transmog_plus_aah_store_049_s7.sql`); Back is left of the action button, Options right of it. S8: Options lists an entry's colors and tiers as previews (ten per page, the Sets page's cells; an option of only helm and shoulders is shown on the full set of its color); the ten remaining Tier 11 and Tier 20 colors (`mod_transmog_plus_aah_store_050_s8.sql`).
