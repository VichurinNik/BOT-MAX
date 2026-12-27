using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Shop.Migrations
{
    /// <inheritdoc />
    public partial class OrderUnitsAndDelivery : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(
                name: "positive_line",
                table: "Line");

            migrationBuilder.AddColumn<string>(
                name: "DeliveryCity",
                table: "Order",
                type: "text",
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "DeliveryFee",
                table: "Order",
                type: "numeric",
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "DistanceKm",
                table: "Order",
                type: "numeric",
                nullable: true);

            migrationBuilder.AddColumn<decimal>(
                name: "QuotedDeliveryFee",
                table: "Order",
                type: "numeric",
                nullable: true);

            migrationBuilder.AlterColumn<decimal>(
                name: "EstimatedUnitWeightGrams",
                table: "Offer",
                type: "numeric",
                nullable: true,
                oldClrType: typeof(decimal),
                oldType: "numeric");

            migrationBuilder.AlterColumn<decimal>(
                name: "EstimatedUnitWeightGrams",
                table: "Line",
                type: "numeric",
                nullable: true,
                oldClrType: typeof(decimal),
                oldType: "numeric");

            migrationBuilder.AddColumn<int>(
                name: "WeightGrams",
                table: "Line",
                type: "integer",
                nullable: false,
                defaultValue: 0);

            migrationBuilder.AddCheckConstraint(
                name: "positive_line",
                table: "Line",
                sql: "\"Quantity\" >= 0 AND \"WeightGrams\" >= 0 AND (\"Quantity\" > 0 OR \"WeightGrams\" > 0)\nAND (\"Quantity\" = 0 OR \"EstimatedUnitWeightGrams\" IS NOT NULL)\nAND (\"WeightGrams\" = 0 OR \"PricePerKg\" IS NOT NULL)\nAND \"ActualWeightGrams\" > 0");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropCheckConstraint(
                name: "positive_line",
                table: "Line");

            migrationBuilder.DropColumn(
                name: "DeliveryCity",
                table: "Order");

            migrationBuilder.DropColumn(
                name: "DeliveryFee",
                table: "Order");

            migrationBuilder.DropColumn(
                name: "DistanceKm",
                table: "Order");

            migrationBuilder.DropColumn(
                name: "QuotedDeliveryFee",
                table: "Order");

            migrationBuilder.DropColumn(
                name: "WeightGrams",
                table: "Line");

            migrationBuilder.AlterColumn<decimal>(
                name: "EstimatedUnitWeightGrams",
                table: "Offer",
                type: "numeric",
                nullable: false,
                defaultValue: 0m,
                oldClrType: typeof(decimal),
                oldType: "numeric",
                oldNullable: true);

            migrationBuilder.AlterColumn<decimal>(
                name: "EstimatedUnitWeightGrams",
                table: "Line",
                type: "numeric",
                nullable: false,
                defaultValue: 0m,
                oldClrType: typeof(decimal),
                oldType: "numeric",
                oldNullable: true);

            migrationBuilder.AddCheckConstraint(
                name: "positive_line",
                table: "Line",
                sql: "\"Quantity\" > 0 AND \"ActualWeightGrams\" > 0");
        }
    }
}
