using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace SchoolGradingApi.Migrations
{
    /// <inheritdoc />
    public partial class AddAssignmentMaxMarks : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "MaxMarks",
                table: "teaching_assignments",
                type: "int",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 1,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 2,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 3,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 4,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 5,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 6,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 7,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 8,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 9,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 10,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 11,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 12,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 13,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 14,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 15,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 16,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 17,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 18,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 19,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 20,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 21,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 22,
                column: "MaxMarks",
                value: 100);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 23,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 24,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.UpdateData(
                table: "teaching_assignments",
                keyColumn: "Id",
                keyValue: 25,
                column: "MaxMarks",
                value: 60);

            migrationBuilder.Sql(
                "UPDATE teaching_assignments ta JOIN subjects s ON s.Id = ta.SubjectId SET ta.MaxMarks = s.MaxMarks;");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "MaxMarks",
                table: "teaching_assignments");
        }
    }
}
