using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace SchoolGradingApi.Migrations
{
    /// <inheritdoc />
    public partial class AddAiReview : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "ai_review",
                table: "students",
                type: "text",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ai_review_source",
                table: "students",
                type: "varchar(20)",
                maxLength: 20,
                nullable: true);

            migrationBuilder.AddColumn<DateTime>(
                name: "ai_review_updated_at",
                table: "students",
                type: "datetime",
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "is_demo",
                table: "students",
                type: "tinyint(1)",
                nullable: false,
                defaultValue: false);

            // Which students are synthetic demo data?
            // NOT chosen by Id, name or roll number: an existing database (XAMPP, Azure, a school's
            // own data) keeps is_demo = 0 for EVERY row, because real students must never be sent to
            // the external AI service.
            // Only a FRESH database marks its rows as demo: InitialCreate took the session lock
            // 'school_grading_fresh_seed' right after inserting the seed rows, in this same
            // "dotnet ef database update" run (EF keeps one connection open for the whole run). So the
            // lock is held here only when every student in the table was inserted by the seed a moment
            // ago. On an existing database InitialCreate does not run again, the lock is not held, and
            // this UPDATE changes nothing. (Apply migrations with "dotnet ef database update": each run
            // is its own process and connection, so the lock never outlives the run that seeded.)
            migrationBuilder.Sql(
                "UPDATE students SET is_demo = 1 " +
                "WHERE IS_USED_LOCK('school_grading_fresh_seed') = CONNECTION_ID();");
            migrationBuilder.Sql("DO RELEASE_LOCK('school_grading_fresh_seed');");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "ai_review",
                table: "students");

            migrationBuilder.DropColumn(
                name: "ai_review_source",
                table: "students");

            migrationBuilder.DropColumn(
                name: "ai_review_updated_at",
                table: "students");

            migrationBuilder.DropColumn(
                name: "is_demo",
                table: "students");
        }
    }
}
