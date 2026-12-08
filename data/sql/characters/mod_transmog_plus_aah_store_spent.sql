-- mod-transmog-plus-aah: transmog points spent per account (package S1, 2026-12-07).
-- The balance is the points earned (Transmog.Store.PointsTable, written by mod-paragon-aah)
-- minus this.
CREATE TABLE IF NOT EXISTS `mod_transmog_plus_store_spent` (
    `account_id` INT UNSIGNED NOT NULL,
    `spent`      INT UNSIGNED NOT NULL DEFAULT 0,
    PRIMARY KEY (`account_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='mod-transmog-plus-aah: transmog points spent';
