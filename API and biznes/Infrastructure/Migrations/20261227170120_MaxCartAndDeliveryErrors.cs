using System;
using Microsoft.EntityFrameworkCore.Migrations;
using Npgsql.EntityFrameworkCore.PostgreSQL.Metadata;

#nullable disable

namespace Shop.Migrations
{
    /// <inheritdoc />
    public partial class MaxCartAndDeliveryErrors : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "Error",
                table: "Notice",
                type: "text",
                nullable: true);

            migrationBuilder.CreateTable(
                name: "MaxCart",
                columns: table => new
                {
                    Id = table.Column<long>(type: "bigint", nullable: false)
                        .Annotation("Npgsql:ValueGenerationStrategy", NpgsqlValueGenerationStrategy.IdentityByDefaultColumn),
                    UserId = table.Column<long>(type: "bigint", nullable: false),
                    PoolId = table.Column<long>(type: "bigint", nullable: false),
                    Version = table.Column<int>(type: "integer", nullable: false),
                    ItemsJson = table.Column<string>(type: "text", nullable: false),
                    DraftId = table.Column<long>(type: "bigint", nullable: true),
                    EditingOrderId = table.Column<long>(type: "bigint", nullable: true),
                    OriginalAction = table.Column<Guid>(type: "uuid", nullable: true),
                    EditConfirm = table.Column<Guid>(type: "uuid", nullable: true),
                    EditCancel = table.Column<Guid>(type: "uuid", nullable: true),
                    CreatedAt = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false),
                    UpdatedAt = table.Column<DateTimeOffset>(type: "timestamp with time zone", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_MaxCart", x => x.Id);
                    table.ForeignKey(
                        name: "FK_MaxCart_Order_DraftId",
                        column: x => x.DraftId,
                        principalTable: "Order",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_MaxCart_Order_EditingOrderId",
                        column: x => x.EditingOrderId,
                        principalTable: "Order",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                    table.ForeignKey(
                        name: "FK_MaxCart_Pool_PoolId",
                        column: x => x.PoolId,
                        principalTable: "Pool",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_MaxCart_DraftId",
                table: "MaxCart",
                column: "DraftId");

            migrationBuilder.CreateIndex(
                name: "IX_MaxCart_EditCancel",
                table: "MaxCart",
                column: "EditCancel",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_MaxCart_EditConfirm",
                table: "MaxCart",
                column: "EditConfirm",
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_MaxCart_EditingOrderId",
                table: "MaxCart",
                column: "EditingOrderId");

            migrationBuilder.CreateIndex(
                name: "IX_MaxCart_PoolId",
                table: "MaxCart",
                column: "PoolId");

            migrationBuilder.CreateIndex(
                name: "IX_MaxCart_UserId_PoolId",
                table: "MaxCart",
                columns: new[] { "UserId", "PoolId" },
                unique: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "MaxCart");

            migrationBuilder.DropColumn(
                name: "Error",
                table: "Notice");
        }
    }
}
