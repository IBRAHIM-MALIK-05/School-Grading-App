START TRANSACTION;
CREATE TABLE `password_reset_requests` (
    `Id` int NOT NULL AUTO_INCREMENT,
    `UserId` int NOT NULL,
    `status` varchar(20) NOT NULL,
    `pending_key` varchar(40) NULL,
    `requested_at` datetime NOT NULL,
    `handled_at` datetime NULL,
    `handled_by_admin_id` int NULL,
    PRIMARY KEY (`Id`),
    CONSTRAINT `FK_password_reset_requests_users_UserId` FOREIGN KEY (`UserId`) REFERENCES `users` (`Id`) ON DELETE CASCADE,
    CONSTRAINT `FK_password_reset_requests_users_handled_by_admin_id` FOREIGN KEY (`handled_by_admin_id`) REFERENCES `users` (`Id`) ON DELETE SET NULL
);

CREATE INDEX `IX_password_reset_requests_handled_by_admin_id` ON `password_reset_requests` (`handled_by_admin_id`);

CREATE UNIQUE INDEX `IX_password_reset_requests_pending_key` ON `password_reset_requests` (`pending_key`);

CREATE INDEX `IX_password_reset_requests_status_requested_at` ON `password_reset_requests` (`status`, `requested_at`);

CREATE INDEX `IX_password_reset_requests_UserId_requested_at` ON `password_reset_requests` (`UserId`, `requested_at`);

INSERT INTO `__EFMigrationsHistory` (`MigrationId`, `ProductVersion`)
VALUES ('20261208202422_AddPasswordResetRequests', '10.0.12');

COMMIT;

