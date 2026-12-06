using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace SchoolGradingApi.Migrations
{
    /// <inheritdoc />
    public partial class AddExamName : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "exam_name",
                table: "school_settings",
                type: "varchar(100)",
                maxLength: 100,
                nullable: false,
                defaultValue: "Final Term");

            migrationBuilder.UpdateData(
                table: "school_settings",
                keyColumn: "Id",
                keyValue: 1,
                column: "exam_name",
                value: "Final Term");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "exam_name",
                table: "school_settings");
        }
    }
}
