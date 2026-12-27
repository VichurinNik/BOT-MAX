using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Shop.Migrations
{
    /// <inheritdoc />
    public partial class PiecePricing : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(
                name: "positive_price",
                table: "Product");

            migrationBuilder.AlterColumn<decimal>(
                name: "PricePerKg",
                table: "Product",
                type: "numeric",
                nullable: true,
                oldClrType: typeof(decimal),
                oldType: "numeric");

            migrationBuilder.AlterColumn<decimal>(
                name: "EstimatedUnitWeightGrams",
                table: "Product",
                type: "numeric",
                nullable: true,
                oldClrType: typeof(decimal),
                oldType: "numeric");

            migrationBuilder.AddColumn<decimal>(
                name: "PricePerPiece",
                table: "Product",
                type: "numeric",
                nullable: true);

            migrationBuilder.AlterColumn<decimal>(
                name: "PricePerKg",
                table: "Offer",
                type: "numeric",
                nullable: true,
                oldClrType: typeof(decimal),
                oldType: "numeric");

            migrationBuilder.AddColumn<decimal>(
                name: "PricePerPiece",
                table: "Offer",
                type: "numeric",
                nullable: true);

            migrationBuilder.AlterColumn<decimal>(
                name: "PricePerKg",
                table: "Line",
                type: "numeric",
                nullable: true,
                oldClrType: typeof(decimal),
                oldType: "numeric");

            migrationBuilder.AddColumn<decimal>(
                name: "PricePerPiece",
                table: "Line",
                type: "numeric",
                nullable: true);

            migrationBuilder.AddCheckConstraint(
                name: "positive_price",
                table: "Product",
                sql: "num_nonnulls(\"PricePerKg\", \"PricePerPiece\") = 1 AND COALESCE(\"PricePerKg\",\"PricePerPiece\") > 0 AND \"EstimatedUnitWeightGrams\" > 0");

            migrationBuilder.AddCheckConstraint(
                name: "offer_price",
                table: "Offer",
                sql: "num_nonnulls(\"PricePerKg\", \"PricePerPiece\") = 1 AND COALESCE(\"PricePerKg\",\"PricePerPiece\") > 0");

            migrationBuilder.AddCheckConstraint(
                name: "line_price",
                table: "Line",
                sql: "num_nonnulls(\"PricePerKg\", \"PricePerPiece\") = 1 AND COALESCE(\"PricePerKg\",\"PricePerPiece\") > 0");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(
                name: "positive_price",
                table: "Product");

            migrationBuilder.DropCheckConstraint(
                name: "offer_price",
                table: "Offer");

            migrationBuilder.DropCheckConstraint(
                name: "line_price",
                table: "Line");

            migrationBuilder.DropColumn(
                name: "PricePerPiece",
                table: "Product");

            migrationBuilder.DropColumn(
                name: "PricePerPiece",
                table: "Offer");

            migrationBuilder.DropColumn(
                name: "PricePerPiece",
                table: "Line");

            migrationBuilder.AlterColumn<decimal>(
                name: "PricePerKg",
                table: "Product",
                type: "numeric",
                nullable: false,
                defaultValue: 0m,
                oldClrType: typeof(decimal),
                oldType: "numeric",
                oldNullable: true);

            migrationBuilder.AlterColumn<decimal>(
                name: "EstimatedUnitWeightGrams",
                table: "Product",
                type: "numeric",
                nullable: false,
                defaultValue: 0m,
                oldClrType: typeof(decimal),
                oldType: "numeric",
                oldNullable: true);

            migrationBuilder.AlterColumn<decimal>(
                name: "PricePerKg",
                table: "Offer",
                type: "numeric",
                nullable: false,
                defaultValue: 0m,
                oldClrType: typeof(decimal),
                oldType: "numeric",
                oldNullable: true);

            migrationBuilder.AlterColumn<decimal>(
                name: "PricePerKg",
                table: "Line",
                type: "numeric",
                nullable: false,
                defaultValue: 0m,
                oldClrType: typeof(decimal),
                oldType: "numeric",
                oldNullable: true);

            migrationBuilder.AddCheckConstraint(
                name: "positive_price",
                table: "Product",
                sql: "\"PricePerKg\" > 0 AND \"EstimatedUnitWeightGrams\" > 0");
        }
    }
}
