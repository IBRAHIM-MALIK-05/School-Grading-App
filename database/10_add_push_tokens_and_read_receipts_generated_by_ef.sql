START TRANSACTION;
ALTER TABLE `notifications` ADD `dedup_key` varchar(120) NULL;

ALTER TABLE `notifications` ADD `read_at` datetime NULL;

ALTER TABLE `notifications` ADD `related_notification_id` int NULL;

CREATE TABLE `device_tokens` (
    `Id` int NOT NULL AUTO_INCREMENT,
    `UserId` int NOT NULL,
    `token` text NOT NULL,
    `token_hash` varchar(64) NOT NULL,
    `platform` varchar(20) NOT NULL,
    `updated_at` datetime NOT NULL,
    PRIMARY KEY (`Id`),
    CONSTRAINT `FK_device_tokens_users_UserId` FOREIGN KEY (`UserId`) REFERENCES `users` (`Id`) ON DELETE CASCADE
);

CREATE UNIQUE INDEX `IX_notifications_dedup_key` ON `notifications` (`dedup_key`);

CREATE INDEX `IX_notifications_related_notification_id` ON `notifications` (`related_notification_id`);

CREATE UNIQUE INDEX `IX_device_tokens_token_hash` ON `device_tokens` (`token_hash`);

CREATE INDEX `IX_device_tokens_UserId` ON `device_tokens` (`UserId`);

ALTER TABLE `notifications` ADD CONSTRAINT `FK_notifications_notifications_related_notification_id` FOREIGN KEY (`related_notification_id`) REFERENCES `notifications` (`Id`) ON DELETE SET NULL;

INSERT INTO `__EFMigrationsHistory` (`MigrationId`, `ProductVersion`)
VALUES ('20261208171912_AddPushTokensAndReadReceipts', '10.0.12');

COMMIT;

