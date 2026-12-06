START TRANSACTION;
ALTER TABLE `students` ADD `ai_review` text NULL;

ALTER TABLE `students` ADD `ai_review_source` varchar(20) NULL;

ALTER TABLE `students` ADD `ai_review_updated_at` datetime NULL;

ALTER TABLE `students` ADD `is_demo` tinyint(1) NOT NULL DEFAULT FALSE;

UPDATE students SET is_demo = 1 WHERE IS_USED_LOCK('school_grading_fresh_seed') = CONNECTION_ID();

DO RELEASE_LOCK('school_grading_fresh_seed');

INSERT INTO `__EFMigrationsHistory` (`MigrationId`, `ProductVersion`)
VALUES ('20261206223410_AddAiReview', '10.0.12');

COMMIT;

