-- Recall in Four Hours - the merged project: builds the whole database in one run.
-- Run from the repository root, on an empty database:
--   createdb recall
--   psql -d recall -v ON_ERROR_STOP=1 -f sql/run_all.sql
-- The order is the dependency order of the six parts; each part only references tables of the parts
-- before it. With ON_ERROR_STOP the run stops at the first error, so a half-built database is never
-- mistaken for a complete one.

\echo ===== Part 1: Supply =====
\i sql/part1_supply_postgres_v2.sql
\echo ===== Part 2: Recipes =====
\i sql/part2_recipes_postgres.sql
\echo ===== Part 3: Production & Rework =====
\i sql/part3_production_postgres.sql
\echo ===== Part 4: Packs, Pallets & Tracing =====
\i sql/part4_packs_postgres.sql
\echo ===== Part 5: Distribution =====
\i sql/part5_shipment_postgres.sql
\echo ===== Part 6: Quarantine, Recall & Integration =====
\i sql/part6_recall_postgres.sql

\echo ===== Whole project: every data check must return 0 rows =====
SELECT 'part3' AS part, COUNT(*) AS problems FROM v_part3_data_checks
UNION ALL SELECT 'part4', COUNT(*) FROM v_part4_data_checks
UNION ALL SELECT 'part5', COUNT(*) FROM v_part5_data_checks
UNION ALL SELECT 'part6', COUNT(*) FROM v_part6_data_checks;

\echo ===== Whole project: rows per table =====
SELECT 'supplier' AS table_name, COUNT(*) AS row_count FROM supplier
UNION ALL SELECT 'ingredient', COUNT(*) FROM ingredient
UNION ALL SELECT 'allergen', COUNT(*) FROM allergen
UNION ALL SELECT 'ingredient_allergen', COUNT(*) FROM ingredient_allergen
UNION ALL SELECT 'ingredient_lot', COUNT(*) FROM ingredient_lot
UNION ALL SELECT 'recipe', COUNT(*) FROM recipe
UNION ALL SELECT 'recipe_version', COUNT(*) FROM recipe_version
UNION ALL SELECT 'recipe_version_ingredient', COUNT(*) FROM recipe_version_ingredient
UNION ALL SELECT 'production_batch', COUNT(*) FROM production_batch
UNION ALL SELECT 'batch_input', COUNT(*) FROM batch_input
UNION ALL SELECT 'rework', COUNT(*) FROM rework
UNION ALL SELECT 'product', COUNT(*) FROM product
UNION ALL SELECT 'pack', COUNT(*) FROM pack
UNION ALL SELECT 'pallet', COUNT(*) FROM pallet
UNION ALL SELECT 'pallet_pack', COUNT(*) FROM pallet_pack
UNION ALL SELECT 'shop', COUNT(*) FROM shop
UNION ALL SELECT 'distributor', COUNT(*) FROM distributor
UNION ALL SELECT 'shipment', COUNT(*) FROM shipment
UNION ALL SELECT 'shipment_pallet', COUNT(*) FROM shipment_pallet
UNION ALL SELECT 'quarantine_action', COUNT(*) FROM quarantine_action
UNION ALL SELECT 'recall_action', COUNT(*) FROM recall_action
UNION ALL SELECT 'recall_notice', COUNT(*) FROM recall_notice;
