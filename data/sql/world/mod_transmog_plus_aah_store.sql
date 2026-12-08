-- mod-transmog-plus-aah: the transmog store (package S1, 2026-12-07).
-- Read at worldserver startup. section: 1 Weapons, 2 Armor, 3 Ensembles, 4 Rewards.
--   price          transmog points (Ensembles 2-3, weapons and single pieces 1-2: Tom)
--   icon_item      item whose icon the store shows (0 = the first item)
--   ensemble_item  usable item that unlocks this entry (Rewards; spell 343015); 0 = none
--   reward_level   Rewards: the Paragon level whose reward unlocks it (shown in the tooltip)
--   category       label for the store's source/tier filter (no ':')
CREATE TABLE IF NOT EXISTS `mod_transmog_plus_store` (
    `id`            INT UNSIGNED NOT NULL,
    `section`       TINYINT UNSIGNED NOT NULL,
    `name`          VARCHAR(100) NOT NULL,
    `price`         INT UNSIGNED NOT NULL DEFAULT 0,
    `icon_item`     INT UNSIGNED NOT NULL DEFAULT 0,
    `ensemble_item` INT UNSIGNED NOT NULL DEFAULT 0,
    `reward_level`  SMALLINT UNSIGNED NOT NULL DEFAULT 0,
    `category`      VARCHAR(60) NOT NULL DEFAULT '',
    `sort`          INT UNSIGNED NOT NULL DEFAULT 0,
    PRIMARY KEY (`id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-transmog-plus-aah: transmog store entries';

CREATE TABLE IF NOT EXISTS `mod_transmog_plus_store_item` (
    `store_id` INT UNSIGNED NOT NULL,
    `item_id`  INT UNSIGNED NOT NULL,
    PRIMARY KEY (`store_id`, `item_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-transmog-plus-aah: appearances each store entry unlocks';

-- 343015 Ensemble: the spell on Ensemble items (instant, dummy effect on the caster; the item is
-- used up). Script spell_transmog_ensemble unlocks the store entry whose ensemble_item is the item
-- used. Also a row in the client patch's Spell.dbc (mod-paragon-aah's builder), with the text
-- "Collect the appearances of this armor set."
DELETE FROM `spell_dbc` WHERE `ID` = 343015;
INSERT INTO `spell_dbc`
    (`ID`, `Attributes`, `AttributesEx3`, `CastingTimeIndex`, `DurationIndex`, `RangeIndex`,
     `EquippedItemClass`, `Effect_1`, `EffectDieSides_1`, `EffectBasePoints_1`, `ImplicitTargetA_1`,
     `EffectAura_1`, `EffectMiscValue_1`, `SpellIconID`, `Name_Lang_enUS`, `SpellClassSet`, `SchoolMask`)
VALUES
    (343015, 0, 0, 1, 0, 1,
     -1, 3, 0, 0, 1,
     0, 0, 1, 'Ensemble', 0, 1);

DELETE FROM `spell_script_names` WHERE `spell_id` = 343015;
INSERT INTO `spell_script_names` (`spell_id`, `ScriptName`) VALUES (343015, 'spell_transmog_ensemble');
