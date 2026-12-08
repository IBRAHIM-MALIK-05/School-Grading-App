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
    }
}
