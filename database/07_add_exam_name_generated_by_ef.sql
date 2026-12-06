START TRANSACTION;
ALTER TABLE `school_settings` ADD `exam_name` varchar(100) NOT NULL DEFAULT 'Final Term';

UPDATE `school_settings` SET `exam_name` = 'Final Term'
WHERE `Id` = 1;
SELECT ROW_COUNT();


INSERT INTO `__EFMigrationsHistory` (`MigrationId`, `ProductVersion`)
VALUES ('20261206193132_AddExamName', '10.0.12');

COMMIT;

