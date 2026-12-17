-- mod-transmog-plus-aah S2.1 (2026-12-08): the Ironforge Guard's Shirt (901017) is no longer part
-- of the Ironforge Guard Armor reward set (store entry 12). Its sleeves are now on the
-- chestguard's display in the client patch; the item row stays for collections that hold it.
DELETE FROM `mod_transmog_plus_store_item` WHERE `store_id` = 12 AND `item_id` = 901017;
