using System;
using Microsoft.EntityFrameworkCore.Migrations;
using MySql.EntityFrameworkCore.Metadata;

#nullable disable

namespace SchoolGradingApi.Migrations
{
    /// <inheritdoc />
    public partial class AddArchivedResults : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "archived_results",
                columns: table => new
                {
                    Id = table.Column<int>(type: "int", nullable: false)
                        .Annotation("MySQL:ValueGenerationStrategy", MySQLValueGenerationStrategy.IdentityColumn),
                    ExamName = table.Column<string>(type: "varchar(100)", maxLength: 100, nullable: false),
                    ArchivedAt = table.Column<DateTime>(type: "datetime", nullable: false),
                    ClassId = table.Column<int>(type: "int", nullable: true),
                    ClassName = table.Column<string>(type: "varchar(60)", maxLength: 60, nullable: false),
                    StudentId = table.Column<int>(type: "int", nullable: true),
                    StudentName = table.Column<string>(type: "varchar(100)", maxLength: 100, nullable: false),
                    RollNo = table.Column<string>(type: "varchar(10)", maxLength: 10, nullable: false),
                    ClassTeacherName = table.Column<string>(type: "varchar(100)", maxLength: 100, nullable: true),
                    TotalObtained = table.Column<int>(type: "int", nullable: false),
                    TotalMax = table.Column<int>(type: "int", nullable: false),
                    Percentage = table.Column<double>(type: "double", nullable: false),
                    Grade = table.Column<string>(type: "varchar(5)", maxLength: 5, nullable: false),
                    Remarks = table.Column<string>(type: "varchar(1000)", maxLength: 1000, nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_archived_results", x => x.Id);
                })
                .Annotation("MySQL:Charset", "utf8mb4");

            migrationBuilder.CreateTable(
                name: "archived_result_marks",
                columns: table => new
                {
                    Id = table.Column<int>(type: "int", nullable: false)
                        .Annotation("MySQL:ValueGenerationStrategy", MySQLValueGenerationStrategy.IdentityColumn),
                    ArchivedResultId = table.Column<int>(type: "int", nullable: false),
                    SubjectName = table.Column<string>(type: "varchar(60)", maxLength: 60, nullable: false),
                    MaxMarks = table.Column<int>(type: "int", nullable: false),
                    Obtained = table.Column<int>(type: "int", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_archived_result_marks", x => x.Id);
                    table.ForeignKey(
                        name: "FK_archived_result_marks_archived_results_ArchivedResultId",
                        column: x => x.ArchivedResultId,
                        principalTable: "archived_results",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                })
                .Annotation("MySQL:Charset", "utf8mb4");

            migrationBuilder.CreateIndex(
                name: "IX_archived_result_marks_ArchivedResultId",
                table: "archived_result_marks",
                column: "ArchivedResultId");

            migrationBuilder.CreateIndex(
                name: "IX_archived_results_ExamName_ClassName_RollNo",
                table: "archived_results",
                columns: new[] { "ExamName", "ClassName", "RollNo" },
                unique: true);

            // Seed Assessment 1 previous exam results so previous term history is immediately visible
            migrationBuilder.Sql(@"
                INSERT INTO archived_results
                    (Id, ExamName, ArchivedAt, ClassId, ClassName, StudentId, StudentName, RollNo, ClassTeacherName, TotalObtained, TotalMax, Percentage, Grade, Remarks)
                VALUES
                    (1, 'Assessment 1', '2026-10-15 09:00:00', 3, 'Class 9 - A', 11, 'Saad',   '01', 'Teacher Maryam', 258, 380, 67.9, 'B',  'Saad excelled in Biology with solid work in English. Extra practice in Mathematics will raise overall results.'),
                    (2, 'Assessment 1', '2026-10-15 09:00:00', 3, 'Class 9 - A', 12, 'Zara',   '02', 'Teacher Maryam', 329, 380, 86.6, 'A+', 'Zara performed strongly across all subjects, led by Biology. Keep up this high standard!'),
                    (3, 'Assessment 1', '2026-10-15 09:00:00', 3, 'Class 9 - A', 13, 'Hamza',  '03', 'Teacher Maryam', 234, 380, 61.6, 'B',  'Hamza showed steady work in Mathematics and Biology, while Chemistry needs focus. Daily revision in Chemistry will help.'),
                    (4, 'Assessment 1', '2026-10-15 09:00:00', 3, 'Class 9 - A', 14, 'Ayesha', '04', 'Teacher Maryam', 322, 380, 84.7, 'A+', 'Ayesha achieved strong results across all subjects, led by Physics. Keep up this steady standard!'),
                    (5, 'Assessment 1', '2026-10-15 09:00:00', 3, 'Class 9 - A', 15, 'Bilal',  '05', 'Teacher Maryam', 212, 380, 55.8, 'C',  'Bilal did steadily in Physics, while Mathematics needs closer attention. Regular practice in Mathematics will help.'),
                    (6, 'Assessment 1', '2026-10-15 09:00:00', 2, 'Class 8 - B', 6,  'Sarah',  '01', 'Teacher Sania',  313, 380, 82.4, 'A+', 'Sarah achieved strong results across all subjects, led by Mathematics. Keep up this fine standard!'),
                    (7, 'Assessment 1', '2026-10-15 09:00:00', 2, 'Class 8 - B', 7,  'Ahmed',  '02', 'Teacher Sania',  281, 380, 73.9, 'A',  'Ahmed achieved strong, well-balanced results across all subjects. Keep up this steady work!'),
                    (8, 'Assessment 1', '2026-10-15 09:00:00', 2, 'Class 8 - B', 8,  'Mariam', '03', 'Teacher Sania',  230, 380, 60.5, 'B',  'Mariam showed steady work in Physics, while Mathematics needs closer attention. Daily practice in Mathematics will help.');

                INSERT INTO archived_result_marks (ArchivedResultId, SubjectName, MaxMarks, Obtained)
                VALUES
                    (1, 'English', 100, 70), (1, 'Mathematics', 100, 62), (1, 'Physics', 60, 39), (1, 'Chemistry', 60, 41), (1, 'Biology', 60, 46),
                    (2, 'English', 100, 86), (2, 'Mathematics', 100, 82), (2, 'Physics', 60, 52), (2, 'Chemistry', 60, 53), (2, 'Biology', 60, 56),
                    (3, 'English', 100, 58), (3, 'Mathematics', 100, 68), (3, 'Physics', 60, 34), (3, 'Chemistry', 60, 33), (3, 'Biology', 60, 41),
                    (4, 'English', 100, 88), (4, 'Mathematics', 100, 79), (4, 'Physics', 60, 54), (4, 'Chemistry', 60, 49), (4, 'Biology', 60, 52),
                    (5, 'English', 100, 54), (5, 'Mathematics', 100, 44), (5, 'Physics', 60, 41), (5, 'Chemistry', 60, 38), (5, 'Biology', 60, 35),
                    (6, 'English', 100, 80), (6, 'Mathematics', 100, 87), (6, 'Physics', 60, 51), (6, 'Chemistry', 60, 45), (6, 'Biology', 60, 50),
                    (7, 'English', 100, 74), (7, 'Mathematics', 100, 76), (7, 'Physics', 60, 44), (7, 'Chemistry', 60, 42), (7, 'Biology', 60, 45),
                    (8, 'English', 100, 61), (8, 'Mathematics', 100, 55), (8, 'Physics', 60, 39), (8, 'Chemistry', 60, 37), (8, 'Biology', 60, 38);
            ");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "archived_result_marks");

            migrationBuilder.DropTable(
                name: "archived_results");
        }
    }
}
