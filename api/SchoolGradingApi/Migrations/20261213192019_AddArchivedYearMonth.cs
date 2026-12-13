using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace SchoolGradingApi.Migrations
{
    /// <inheritdoc />
    public partial class AddArchivedYearMonth : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_archived_results_ExamName_ClassName_RollNo",
                table: "archived_results");

            migrationBuilder.AddColumn<int>(
                name: "ArchivedMonth",
                table: "archived_results",
                type: "int",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddColumn<int>(
                name: "ArchivedYear",
                table: "archived_results",
                type: "int",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.Sql(
                "UPDATE archived_results SET ArchivedYear = YEAR(ArchivedAt), ArchivedMonth = MONTH(ArchivedAt);");

            migrationBuilder.CreateIndex(
                name: "IX_archived_results_ArchivedYear_ArchivedMonth",
                table: "archived_results",
                columns: new[] { "ArchivedYear", "ArchivedMonth" });

            migrationBuilder.CreateIndex(
                name: "IX_archived_results_ArchivedYear_ArchivedMonth_ExamName_ClassNa~",
                table: "archived_results",
                columns: new[] { "ArchivedYear", "ArchivedMonth", "ExamName", "ClassName", "RollNo" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropIndex(
                name: "IX_archived_results_ArchivedYear_ArchivedMonth",
                table: "archived_results");

            migrationBuilder.DropIndex(
                name: "IX_archived_results_ArchivedYear_ArchivedMonth_ExamName_ClassNa~",
                table: "archived_results");

            migrationBuilder.DropColumn(
                name: "ArchivedMonth",
                table: "archived_results");

            migrationBuilder.DropColumn(
                name: "ArchivedYear",
                table: "archived_results");

            migrationBuilder.CreateIndex(
                name: "IX_archived_results_ExamName_ClassName_RollNo",
                table: "archived_results",
                columns: new[] { "ExamName", "ClassName", "RollNo" },
                unique: true);
        }
    }
}
