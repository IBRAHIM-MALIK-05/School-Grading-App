using System;
using Microsoft.EntityFrameworkCore.Migrations;
using MySql.EntityFrameworkCore.Metadata;

#nullable disable

namespace SchoolGradingApi.Migrations
{
    /// <inheritdoc />
    public partial class AddPasswordResetRequests : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.CreateTable(
                name: "password_reset_requests",
                columns: table => new
                {
                    Id = table.Column<int>(type: "int", nullable: false)
                        .Annotation("MySQL:ValueGenerationStrategy", MySQLValueGenerationStrategy.IdentityColumn),
                    UserId = table.Column<int>(type: "int", nullable: false),
                    status = table.Column<string>(type: "varchar(20)", maxLength: 20, nullable: false),
                    pending_key = table.Column<string>(type: "varchar(40)", maxLength: 40, nullable: true),
                    requested_at = table.Column<DateTime>(type: "datetime", nullable: false),
                    handled_at = table.Column<DateTime>(type: "datetime", nullable: true),
                    handled_by_admin_id = table.Column<int>(type: "int", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_password_reset_requests", x => x.Id);
                    table.ForeignKey(
                        name: "FK_password_reset_requests_users_UserId",
                        column: x => x.UserId,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_password_reset_requests_users_handled_by_admin_id",
                        column: x => x.handled_by_admin_id,
                        principalTable: "users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.SetNull);
                })
                .Annotation("MySQL:Charset", "utf8mb4");

            migrationBuilder.CreateIndex(
                name: "IX_password_reset_requests_handled_by_admin_id",
                table: "password_reset_requests",
                column: "handled_by_admin_id");

            migrationBuilder.CreateIndex(
                name: "IX_password_reset_requests_pending_key",
                table: "password_reset_requests",
                column: "pending_key",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_password_reset_requests_status_requested_at",
                table: "password_reset_requests",
                columns: new[] { "status", "requested_at" });

            migrationBuilder.CreateIndex(
                name: "IX_password_reset_requests_UserId_requested_at",
                table: "password_reset_requests",
                columns: new[] { "UserId", "requested_at" });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "password_reset_requests");
        }
    }
}
