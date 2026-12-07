-- AaH fork (2026-12-04): characters whose earlier quest choice rewards have been collected
-- (Transmog.QuestChoices.Backlog). One row per character; delete a row to run it again.
CREATE TABLE IF NOT EXISTS `mod_transmog_plus_quest_backlog` (
    `guid` INT UNSIGNED NOT NULL COMMENT 'characters.guid',
    PRIMARY KEY (`guid`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
