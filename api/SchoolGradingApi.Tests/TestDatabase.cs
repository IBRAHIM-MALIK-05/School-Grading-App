using Microsoft.EntityFrameworkCore;
using MySql.Data.MySqlClient;
using SchoolGradingApi.database;

namespace SchoolGradingApi.Tests
{
    // The throwaway database the tests use. Its name MUST start with zz_ (the tests change data).
    //   default: server=127.0.0.1;port=3306;database=zz_api_tests;user=root;password=;  (XAMPP MariaDB)
    //   or set SCHOOL_GRADING_TEST_DB to another connection string.
    // Created fresh with the EF migrations once per test run (so the seed students are demo rows),
    // copied to <name>_seed, and copied back by Reset() before every test.
    public static class TestDatabase
    {
        public static readonly string ConnectionString =
            Environment.GetEnvironmentVariable("SCHOOL_GRADING_TEST_DB")
            ?? "server=127.0.0.1;port=3306;database=zz_api_tests;user=root;password=;";

        public static readonly string Name = new MySqlConnectionStringBuilder(ConnectionString).Database;
        private static string SeedName => Name + "_seed";

        private static readonly string[] Tables =
        {
            "users", "subjects", "classes", "students", "teaching_assignments", "marks", "student_removals",
            "school_settings", "notifications", "device_tokens", "password_reset_requests",
            "archived_results", "archived_result_marks", "__EFMigrationsHistory"
        };

        private static readonly object Gate = new object();
        private static bool _created;

        // A connection to the server without a default database (to create / drop databases)
        private static MySqlConnection ServerConnection()
        {
            var b = new MySqlConnectionStringBuilder(ConnectionString) { Database = "" };
            var c = new MySqlConnection(b.ConnectionString);
            c.Open();
            return c;
        }

        public static MySqlConnection Open()
        {
            var c = new MySqlConnection(ConnectionString);
            c.Open();
            return c;
        }

        public static AppDbContext NewContext(string? connectionString = null)
        {
            var options = new DbContextOptionsBuilder<AppDbContext>()
                .UseMySQL(connectionString ?? ConnectionString)
                .AddInterceptors(new MariaDbFix())
                .Options;
            return new AppDbContext(options);
        }

        public static void Recreate(MySqlConnection server, string name)
        {
            if (!name.StartsWith("zz_")) throw new InvalidOperationException("Refusing to touch database " + name);
            Execute(server, "DROP DATABASE IF EXISTS `" + name + "`");
            Execute(server, "CREATE DATABASE `" + name + "` CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci");
        }

        // Once per run: fresh database through the migrations + a copy of it to reset from
        public static void EnsureCreated()
        {
            lock (Gate)
            {
                if (_created) return;
                if (!Name.StartsWith("zz_"))
                    throw new InvalidOperationException("The test database name must start with zz_ (it is dropped and re-created).");
                using (var server = ServerConnection())
                {
                    Recreate(server, Name);
                    Recreate(server, SeedName);
                }
                using (var db = NewContext()) db.Database.Migrate();
                using (var c = Open())
                {
                    foreach (var t in Tables)
                    {
                        Execute(c, "CREATE TABLE `" + SeedName + "`.`" + t + "` LIKE `" + Name + "`.`" + t + "`");
                        Execute(c, "INSERT INTO `" + SeedName + "`.`" + t + "` SELECT * FROM `" + Name + "`.`" + t + "`");
                    }
                }
                _created = true;
            }
        }

        // Every table back to the fresh seed data (fast: about 300 small rows)
        public static void Reset()
        {
            EnsureCreated();
            using var c = Open();
            Execute(c, "SET FOREIGN_KEY_CHECKS = 0");
            foreach (var t in Tables)
            {
                Execute(c, "DELETE FROM `" + t + "`");
                Execute(c, "INSERT INTO `" + t + "` SELECT * FROM `" + SeedName + "`.`" + t + "`");
            }
            Execute(c, "SET FOREIGN_KEY_CHECKS = 1");
        }

        public static void Execute(MySqlConnection c, string sql)
        {
            using var cmd = new MySqlCommand(sql, c);
            cmd.ExecuteNonQuery();
        }

        public static object? Scalar(string sql)
        {
            using var c = Open();
            using var cmd = new MySqlCommand(sql, c);
            var value = cmd.ExecuteScalar();
            return value is DBNull ? null : value;
        }

        // (review, source, updated at) as saved in students
        public static (string? Review, string? Source, DateTime? UpdatedAt) Review(int studentId)
        {
            using var c = Open();
            using var cmd = new MySqlCommand(
                "SELECT ai_review, ai_review_source, ai_review_updated_at FROM students WHERE Id = " + studentId, c);
            using var r = cmd.ExecuteReader();
            r.Read();
            return (r.IsDBNull(0) ? null : r.GetString(0), r.IsDBNull(1) ? null : r.GetString(1),
                    r.IsDBNull(2) ? null : r.GetDateTime(2));
        }

        public static int? ReviewVersion(int studentId)
        {
            var v = Scalar("SELECT ai_review_version FROM students WHERE Id = " + studentId);
            return v == null ? null : Convert.ToInt32(v);
        }

        public static int? Mark(int studentId, int subjectId)
        {
            var v = Scalar("SELECT Obtained FROM marks WHERE StudentId = " + studentId + " AND SubjectId = " + subjectId);
            return v == null ? null : Convert.ToInt32(v);
        }

        // ----- watching the locks (deterministic race tests) -----

        // Statements that wait for a row lock right now
        public static List<string> RowLockWaits()
        {
            using var c = Open();
            using var cmd = new MySqlCommand(
                "SELECT IFNULL(trx_query, '') FROM information_schema.INNODB_TRX WHERE trx_state = 'LOCK WAIT'", c);
            using var r = cmd.ExecuteReader();
            var list = new List<string>();
            while (r.Read()) list.Add(r.GetString(0));
            return list;
        }

        // Statements that wait for a table lock (LOCK TABLES) right now
        public static List<string> TableLockWaits()
        {
            using var c = Open();
            using var cmd = new MySqlCommand(
                "SELECT IFNULL(INFO, '') FROM information_schema.PROCESSLIST WHERE STATE LIKE 'Waiting for table%'", c);
            using var r = cmd.ExecuteReader();
            var list = new List<string>();
            while (r.Read()) list.Add(r.GetString(0));
            return list;
        }

        // Polls the database (not a fixed sleep). Not faster than every 250 ms: InnoDB refreshes
        // information_schema.INNODB_TRX only when it was not read for 100 ms.
        public static async Task WaitUntil(Func<bool> condition, string what, int seconds = 30)
        {
            var end = DateTime.UtcNow.AddSeconds(seconds);
            while (DateTime.UtcNow < end)
            {
                if (condition()) return;
                await Task.Delay(250);
            }
            throw new TimeoutException("Timed out waiting for: " + what);
        }
    }
}
