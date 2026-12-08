START TRANSACTION;
ALTER TABLE `students` ADD `ai_review_version` int NULL;

INSERT INTO `__EFMigrationsHistory` (`MigrationId`, `ProductVersion`)
VALUES ('20261207203005_AddAiReviewVersion', '10.0.12');

COMMIT;

