-- mod-transmog-plus-aah: package S3.4 (2026-12-08).
-- Pale Rider (Whitemane's Death Knight "Eternal" set, which needs its 3D body models) is dropped
-- from the Eternal Tier 2 sets (Tom). Its helm, shoulders and cloak stay as single store items for
-- every plate wearer (Warrior 1 + Paladin 2 + Death Knight 32 = 35), 1 point each, Armor section.
-- Dreadwyrm Battleplate becomes a regular store Ensemble (no longer a test entry); Ogreskull
-- Boneplate stays a test entry until the Eternal Tier 2 reward (P4) is built.

UPDATE `item_template` SET `name` = 'Pale Rider Helm', `AllowableClass` = 35, `description` = 'Transmog appearance: Pale Rider.' WHERE `entry` = 901190;
UPDATE `item_template` SET `name` = 'Pale Rider Shoulders', `AllowableClass` = 35, `description` = 'Transmog appearance: Pale Rider.' WHERE `entry` = 901191;
UPDATE `item_template` SET `name` = 'Pale Rider Cloak', `AllowableClass` = 35, `description` = 'Transmog appearance: Pale Rider.' WHERE `entry` = 901198;

DELETE FROM `mod_transmog_plus_store_item` WHERE `store_id` IN (30, 33, 34, 35);
DELETE FROM `mod_transmog_plus_store` WHERE `id` IN (30, 33, 34, 35);
INSERT INTO `mod_transmog_plus_store` (`id`, `section`, `name`, `price`, `icon_item`, `ensemble_item`, `reward_level`, `category`, `sort`) VALUES
(33, 2, 'Pale Rider Helm', 1, 901190, 0, 0, 'Pale Rider', 1),
(34, 2, 'Pale Rider Shoulders', 1, 901191, 0, 0, 'Pale Rider', 2),
(35, 2, 'Pale Rider Cloak', 1, 901198, 0, 0, 'Pale Rider', 3);
INSERT INTO `mod_transmog_plus_store_item` (`store_id`, `item_id`) VALUES
(33, 901190),
(34, 901191),
(35, 901198);

UPDATE `mod_transmog_plus_store` SET `category` = 'Legion tier 19', `sort` = 1 WHERE `id` = 32;
