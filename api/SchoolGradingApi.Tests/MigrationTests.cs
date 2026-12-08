using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using MySql.Data.MySqlClient;
using Xunit;

namespace SchoolGradingApi.Tests
{
    // Migration AddAiReview: a fresh database marks its synthetic seed students as demo rows,
    // an existing database that is upgraded keeps EVERY student as a real record (is_demo = 0).
    public class MigrationTests
    {
        [Fact]
        public void A_fresh_database_marks_only_its_seed_students_as_demo()
        {
            TestDatabase.Reset();
            Assert.Equal(25L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM students")));
            Assert.Equal(25L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM students WHERE is_demo = 1")));
            Assert.Equal(0L, Convert.ToInt64(TestDatabase.Scalar("SELECT COUNT(*) FROM students WHERE ai_review IS NOT NULL")));
            Assert.Null(TestDatabase.Scalar("SELECT IS_USED_LOCK('school_grading_fresh_seed')"));   // released
        }

        [Fact]
        public void Upgrading_an_existing_database_leaves_every_student_real()
        {
            // Pooling off: each step gets its own new connection, like two separate
            // "dotnet ef database update" runs (a pooled connection would keep its session)
            var b = new MySqlConnectionStringBuilder(TestDatabase.ConnectionString)
            {
                Database = TestDatabase.Name + "_upgrade",
                Pooling = false
            };
            using (var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString))
            {
                server.Open();
                TestDatabase.Recreate(server, b.Database);
            }
            try
            {
                // the database as it was before this change (all earlier migrations)...
                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.GetService<IMigrator>().Migrate("20261206193132_AddExamName");
                // ...later upgraded on its own
                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.Database.Migrate();

                using var c = new MySqlConnection(b.ConnectionString);
                c.Open();
                using var cmd = new MySqlCommand("SELECT COUNT(*), SUM(is_demo), SUM(ai_review IS NOT NULL) FROM students", c);
                using var r = cmd.ExecuteReader();
                r.Read();
                Assert.Equal(25L, r.GetInt64(0));
                Assert.Equal(0m, r.GetDecimal(1));   // nobody is demo
                Assert.Equal(0m, r.GetDecimal(2));
            }
            finally
            {
                using var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString);
                server.Open();
                TestDatabase.Execute(server, "DROP DATABASE IF EXISTS `" + b.Database + "`");
            }
        }

        [Fact]
        public void Upgrading_to_AddAiReviewVersion_keeps_existing_reviews_untouched_with_null_version()
        {
            var b = new MySqlConnectionStringBuilder(TestDatabase.ConnectionString)
            {
                Database = TestDatabase.Name + "_upgrade_v2",
                Pooling = false
            };
            using (var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString))
            {
                server.Open();
                TestDatabase.Recreate(server, b.Database);
            }
            try
            {
                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.GetService<IMigrator>().Migrate("20261206193132_AddExamName");
                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.GetService<IMigrator>().Migrate("20261206223410_AddAiReview");

                const string oldReview = "Old saved review before version 2.";
                using (var c = new MySqlConnection(b.ConnectionString))
                {
                    c.Open();
                    using var seedCmd = new MySqlCommand(
                        "UPDATE students SET ai_review = @r, ai_review_source = 'fallback', ai_review_updated_at = '2026-12-07 09:00:00' WHERE Id = 11",
                        c);
                    seedCmd.Parameters.AddWithValue("@r", oldReview);
                    seedCmd.ExecuteNonQuery();
                }

                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.Database.Migrate();

                using var check = new MySqlConnection(b.ConnectionString);
                check.Open();
                using var cmd = new MySqlCommand(
                    "SELECT ai_review, ai_review_source, ai_review_version, is_demo FROM students WHERE Id = 11",
                    check);
                using var r = cmd.ExecuteReader();
                r.Read();
                Assert.Equal(oldReview, r.GetString(0));
                Assert.Equal("fallback", r.GetString(1));
                Assert.True(r.IsDBNull(2));          // stays NULL (treated as v1 by GET), never silently overwritten
                Assert.Equal(0, r.GetInt32(3));      // upgraded DB still treats existing students as real
            }
            finally
            {
                using var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString);
                server.Open();
                TestDatabase.Execute(server, "DROP DATABASE IF EXISTS `" + b.Database + "`");
            }
        }

        [Fact]
        public void Upgrading_to_AddPushTokensAndReadReceipts_keeps_legacy_read_at_null_and_supports_long_tokens()
        {
            var b = new MySqlConnectionStringBuilder(TestDatabase.ConnectionString)
            {
                Database = TestDatabase.Name + "_upgrade_push",
                Pooling = false
            };
            using (var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString))
            {
                server.Open();
                TestDatabase.Recreate(server, b.Database);
            }
            try
            {
                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.GetService<IMigrator>().Migrate("20261207203005_AddAiReviewVersion");

                // Insert a legacy IsRead = 1 notification before upgrading
                using (var c = new MySqlConnection(b.ConnectionString))
                {
                    c.Open();
                    using var seedCmd = new MySqlCommand(
                        "INSERT INTO notifications (RecipientUserId, SenderUserId, Type, Title, Message, IsUrgent, IsRead, CreatedAt, NotificationDate, AssignmentId) " +
                        "VALUES (6, 3, 'class_teacher_reminder', 'Legacy', 'Old message', 0, 1, '2026-12-07 08:00:00', '2026-12-07', 8)",
                        c);
                    seedCmd.ExecuteNonQuery();
                }

                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.Database.Migrate();

                using var check = new MySqlConnection(b.ConnectionString);
                check.Open();
                using (var cmd = new MySqlCommand("SELECT IsRead, read_at FROM notifications WHERE Title = 'Legacy'", check))
                using (var r = cmd.ExecuteReader())
                {
                    Assert.True(r.Read());
                    Assert.True(r.GetBoolean(0));
                    Assert.True(r.IsDBNull(1)); // legacy IsRead=1 stays read_at NULL (unknown)
                }

                // 1024-char FCM token fits in TEXT without truncation
                var longToken = new string('t', 1024);
                var hash = new string('a', 64);
                using (var ins = new MySqlCommand(
                    "INSERT INTO device_tokens (UserId, token, token_hash, platform, updated_at) VALUES (6, @tok, @h, 'android', UTC_TIMESTAMP())",
                    check))
                {
                    ins.Parameters.AddWithValue("@tok", longToken);
                    ins.Parameters.AddWithValue("@h", hash);
                    ins.ExecuteNonQuery();
                }
                using (var sel = new MySqlCommand("SELECT CHAR_LENGTH(token) FROM device_tokens WHERE token_hash = @h", check))
                {
                    sel.Parameters.AddWithValue("@h", hash);
                    Assert.Equal(1024L, Convert.ToInt64(sel.ExecuteScalar()));
                }
            }
            finally
            {
                using var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString);
                server.Open();
                TestDatabase.Execute(server, "DROP DATABASE IF EXISTS `" + b.Database + "`");
            }
        }

        [Fact]
        public void Upgrading_to_AddPasswordResetRequests_preserves_existing_data_and_creates_table()
        {
            var b = new MySqlConnectionStringBuilder(TestDatabase.ConnectionString)
            {
                Database = TestDatabase.Name + "_upgrade_reset",
                Pooling = false
            };
            using (var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString))
            {
                server.Open();
                TestDatabase.Recreate(server, b.Database);
            }
            try
            {
                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.GetService<IMigrator>().Migrate("20261208171912_AddPushTokensAndReadReceipts");

                long beforeUsers;
                long beforeStudents;
                using (var c = new MySqlConnection(b.ConnectionString))
                {
                    c.Open();
                    using var uCmd = new MySqlCommand("SELECT COUNT(*) FROM users", c);
                    beforeUsers = Convert.ToInt64(uCmd.ExecuteScalar());
                    using var sCmd = new MySqlCommand("SELECT COUNT(*) FROM students", c);
                    beforeStudents = Convert.ToInt64(sCmd.ExecuteScalar());
                }

                using (var db = TestDatabase.NewContext(b.ConnectionString))
                    db.Database.Migrate();

                using var check = new MySqlConnection(b.ConnectionString);
                check.Open();

                using (var uCmd = new MySqlCommand("SELECT COUNT(*) FROM users", check))
                    Assert.Equal(beforeUsers, Convert.ToInt64(uCmd.ExecuteScalar()));
                using (var sCmd = new MySqlCommand("SELECT COUNT(*) FROM students", check))
                    Assert.Equal(beforeStudents, Convert.ToInt64(sCmd.ExecuteScalar()));

                using (var idx = new MySqlCommand(
                    "SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = 'password_reset_requests' AND index_name = 'IX_password_reset_requests_pending_key' AND non_unique = 0",
                    check))
                {
                    Assert.Equal(1L, Convert.ToInt64(idx.ExecuteScalar()));
                }
            }
            finally
            {
                using var server = new MySqlConnection(new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString);
                server.Open();
                TestDatabase.Execute(server, "DROP DATABASE IF EXISTS `" + b.Database + "`");
            }
        }

        [Fact]
        public void Azure_export_sql_matches_fresh_EF_database_schema_migrations_and_seed_data()
        {
            var repoRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", ".."));
            var sqlPath = Path.Combine(repoRoot, "database", "03_school_grading_export_for_azure.sql");
            Assert.True(File.Exists(sqlPath), "Missing export script at " + sqlPath);

            var efConnBuilder = new MySqlConnectionStringBuilder(TestDatabase.ConnectionString)
            {
                Database = TestDatabase.Name + "_ef_fresh",
                Pooling = false
            };
            var exportConnBuilder = new MySqlConnectionStringBuilder(TestDatabase.ConnectionString)
            {
                Database = TestDatabase.Name + "_azure_export",
                Pooling = false
            };

            var serverConnString = new MySqlConnectionStringBuilder(TestDatabase.ConnectionString) { Database = "" }.ConnectionString;
            using (var server = new MySqlConnection(serverConnString))
            {
                server.Open();
                TestDatabase.Recreate(server, efConnBuilder.Database);
                TestDatabase.Recreate(server, exportConnBuilder.Database);
            }

            try
            {
                using (var db = TestDatabase.NewContext(efConnBuilder.ConnectionString))
                    db.Database.Migrate();

                using (var exportConn = new MySqlConnection(exportConnBuilder.ConnectionString))
                {
                    exportConn.Open();
                    var scriptText = File.ReadAllText(sqlPath);
                    new MySqlScript(exportConn, scriptText).Execute();
                }

                using var efConn = new MySqlConnection(efConnBuilder.ConnectionString);
                using var azConn = new MySqlConnection(exportConnBuilder.ConnectionString);
                efConn.Open();
                azConn.Open();

                Assert.Equal(ReadSchemaColumns(efConn), ReadSchemaColumns(azConn));
                Assert.Equal(ReadSchemaIndexes(efConn), ReadSchemaIndexes(azConn));
                Assert.Equal(ReadSchemaForeignKeys(efConn), ReadSchemaForeignKeys(azConn));
                Assert.Equal(ReadMigrations(efConn), ReadMigrations(azConn));
                Assert.Equal(ReadSeedCounts(efConn), ReadSeedCounts(azConn));
            }
            finally
            {
                using var server = new MySqlConnection(serverConnString);
                server.Open();
                TestDatabase.Execute(server, "DROP DATABASE IF EXISTS `" + efConnBuilder.Database + "`");
                TestDatabase.Execute(server, "DROP DATABASE IF EXISTS `" + exportConnBuilder.Database + "`");
            }
        }

        private static List<string> ReadSchemaColumns(MySqlConnection conn)
        {
            const string sql = @"
                SELECT LOWER(TABLE_NAME), COLUMN_NAME, LOWER(DATA_TYPE), IFNULL(CHARACTER_MAXIMUM_LENGTH, -1), IS_NULLABLE
                FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = DATABASE()
                ORDER BY LOWER(TABLE_NAME), ORDINAL_POSITION";
            var rows = new List<string>();
            using var cmd = new MySqlCommand(sql, conn);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                rows.Add($"{r.GetString(0)}.{r.GetString(1)}:{r.GetString(2)}({r.GetInt64(3)}):{r.GetString(4)}");
            }
            return rows;
        }

        private static List<string> ReadSchemaIndexes(MySqlConnection conn)
        {
            const string sql = @"
                SELECT LOWER(TABLE_NAME), INDEX_NAME, NON_UNIQUE, SEQ_IN_INDEX, COLUMN_NAME
                FROM information_schema.STATISTICS
                WHERE TABLE_SCHEMA = DATABASE()
                ORDER BY LOWER(TABLE_NAME), INDEX_NAME, SEQ_IN_INDEX";
            var rows = new List<string>();
            using var cmd = new MySqlCommand(sql, conn);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                rows.Add($"{r.GetString(0)}.{r.GetString(1)}:nq={r.GetInt32(2)}:{r.GetInt32(3)}={r.GetString(4)}");
            }
            return rows;
        }

        private static List<string> ReadSchemaForeignKeys(MySqlConnection conn)
        {
            const string sql = @"
                SELECT LOWER(kcu.TABLE_NAME), kcu.CONSTRAINT_NAME, kcu.COLUMN_NAME,
                       LOWER(kcu.REFERENCED_TABLE_NAME), kcu.REFERENCED_COLUMN_NAME, rc.DELETE_RULE
                FROM information_schema.KEY_COLUMN_USAGE kcu
                JOIN information_schema.REFERENTIAL_CONSTRAINTS rc
                  ON rc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
                 AND rc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
                 AND rc.TABLE_NAME = kcu.TABLE_NAME
                WHERE kcu.TABLE_SCHEMA = DATABASE() AND kcu.REFERENCED_TABLE_NAME IS NOT NULL
                ORDER BY LOWER(kcu.TABLE_NAME), kcu.CONSTRAINT_NAME, kcu.ORDINAL_POSITION";
            var rows = new List<string>();
            using var cmd = new MySqlCommand(sql, conn);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                rows.Add($"{r.GetString(0)}.{r.GetString(1)}:{r.GetString(2)}->{r.GetString(3)}.{r.GetString(4)}:{r.GetString(5)}");
            }
            return rows;
        }

        private static List<string> ReadMigrations(MySqlConnection conn)
        {
            var rows = new List<string>();
            using var cmd = new MySqlCommand("SELECT MigrationId, ProductVersion FROM `__EFMigrationsHistory` ORDER BY MigrationId", conn);
            using var r = cmd.ExecuteReader();
            while (r.Read())
            {
                rows.Add($"{r.GetString(0)}|{r.GetString(1)}");
            }
            return rows;
        }

        private static List<string> ReadSeedCounts(MySqlConnection conn)
        {
            var tables = new[]
            {
                "users", "subjects", "classes", "students", "teaching_assignments", "marks",
                "school_settings", "notifications", "device_tokens", "password_reset_requests", "student_removals"
            };
            var rows = new List<string>();
            foreach (var table in tables)
            {
                using var cmd = new MySqlCommand($"SELECT COUNT(*) FROM `{table}`", conn);
                rows.Add($"{table}={Convert.ToInt64(cmd.ExecuteScalar())}");
            }
            using (var adminCmd = new MySqlCommand("SELECT LoginId, Role, isDeleted FROM users ORDER BY Id", conn))
            using (var r = adminCmd.ExecuteReader())
            {
                while (r.Read())
                {
                    rows.Add($"user:{r.GetString(0)}:{r.GetString(1)}:{r.GetInt32(2)}");
                }
            }
            return rows;
        }
    }
}
