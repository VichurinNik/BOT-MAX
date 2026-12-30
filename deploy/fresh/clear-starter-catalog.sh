#!/usr/bin/env bash
# One-time cleanup for an unmodified starter catalog on the Fresh 1.0 VPS.
set -euo pipefail
cd '/opt/shop-fresh-1.0/API and biznes'
db=sausage-test-sausage-postgres-1
compose=compose.secure.yaml
for source in CatalogFile RecipeFile; do
  grep -Eq "^      ${source}: (/app/catalog/(syzran|recipes)\.json|\"\")$" "$compose" || {
    echo "Unexpected import configuration: $source" >&2
    exit 1
  }
done
docker exec sausage-test-operations-1 sh /opt/worker.sh backup
cp -n -- "$compose" "$compose.before-catalog-cleanup"
sed -i -e 's@^      CatalogFile: /app/catalog/syzran.json$@      CatalogFile: ""@' \
       -e 's@^      RecipeFile: /app/catalog/recipes.json$@      RecipeFile: ""@' "$compose"
SHOP_HOME=/opt/sausage-secrets docker compose -p sausage-test -f "$compose" config --quiet
docker exec -i "$db" psql -X -v ON_ERROR_STOP=1 -U shop -d sausage \
  -v products="$(cat catalog/syzran.json)" -v recipes="$(cat catalog/recipes.json)" <<'SQL'
BEGIN;
SET LOCAL lock_timeout = '5s';
SELECT pg_advisory_xact_lock(52493471);
LOCK TABLE "Product","Recipe","Part","Ingredient","Pool","Offer","Order" IN SHARE ROW EXCLUSIVE MODE;
CREATE TEMP TABLE seed_products AS SELECT * FROM jsonb_array_elements(:'products'::jsonb);
CREATE TEMP TABLE seed_recipes AS SELECT * FROM jsonb_array_elements(:'recipes'::jsonb);
DO $check$
BEGIN
  IF NOT EXISTS (SELECT FROM "Product") AND NOT EXISTS (SELECT FROM "Recipe") THEN RETURN; END IF;
  IF EXISTS (SELECT FROM "Pool") OR EXISTS (SELECT FROM "Order") OR EXISTS (SELECT FROM "Offer")
    OR (SELECT count(*) FROM "Product") <> 12 OR (SELECT count(*) FROM "Recipe") <> 3
    OR (SELECT count(DISTINCT value->>'name') FROM seed_products) <> 12
    OR (SELECT count(DISTINCT value->>'product') FROM seed_recipes) <> 3
    OR EXISTS (SELECT FROM seed_products s WHERE NOT EXISTS (
      SELECT FROM "Product" p WHERE p."Name" = s.value->>'name'
        AND p."PricePerKg" IS NOT DISTINCT FROM (s.value->>'pricePerKg')::numeric
        AND p."PricePerPiece" IS NOT DISTINCT FROM (s.value->>'pricePerPiece')::numeric
        AND p."EstimatedUnitWeightGrams" IS NOT DISTINCT FROM (s.value->>'estimatedUnitWeightGrams')::numeric
        AND to_jsonb(p."Aliases") = s.value->'aliases'
        AND p."Description" IS NULL AND p."CategoryId" IS NULL AND p."ImageUrl" IS NULL))
    OR EXISTS (SELECT FROM seed_recipes s WHERE NOT EXISTS (
      SELECT FROM "Recipe" r JOIN "Product" p ON p."Id" = r."ProductId"
      WHERE p."Name" = s.value->>'product' AND r."Name" = 'Черновик — ' || p."Name"
        AND NOT r."IsActive" AND r."Version" = 1 AND r."YieldGrams" = (s.value->>'yieldGrams')::numeric
        AND r."Description" = 'Раскладка на одну палку'
        AND r."Notes" = 'Перед применением сверить выход, состав и единицы с владельцем. Мясо в кг, остальные ингредиенты в г.'
        AND (SELECT jsonb_object_agg(i."Name", a."Quantity") FROM "Part" a
             JOIN "Ingredient" i ON i."Id" = a."IngredientId" WHERE a."RecipeId" = r."Id")
          = (s.value->'ingredientsGrams' || jsonb_build_object('Мясо', s.value->'meatKg'))
        AND (SELECT count(*) FROM "Part" a WHERE a."RecipeId" = r."Id") =
          1 + (SELECT count(*) FROM jsonb_object_keys(s.value->'ingredientsGrams'))
        AND NOT EXISTS (SELECT FROM "Part" a JOIN "Ingredient" i ON i."Id" = a."IngredientId"
          WHERE a."RecipeId" = r."Id" AND (a."Notes" IS NOT NULL OR a."Unit" <> CASE WHEN i."Name" = 'Мясо' THEN 1 ELSE 0 END))))
  THEN RAISE EXCEPTION 'Catalog differs from starter data or a sales batch exists. Cleanup cancelled.'; END IF;
END
$check$;
DELETE FROM "Part" WHERE "RecipeId" IN (SELECT "Id" FROM "Recipe");
DELETE FROM "Recipe";
DELETE FROM "Product";
COMMIT;
SELECT (SELECT count(*) FROM "Product") AS products, (SELECT count(*) FROM "Recipe") AS recipes;
SQL
