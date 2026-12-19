-- Recall in Four Hours - Part 3: reset (drops ONLY Part 3 objects)
-- Run this, then sql/part3_production_postgres.sql, to start Part 3 over.
--
-- There is deliberately no CASCADE. If Part 4 (pack.batch_id) or any later part still references
-- production_batch, the DROP below fails and nothing of theirs is touched.
-- Drop the later parts first (reverse order: 6 -> 5 -> 4), then run this file.
--
-- Also note: part1 and part2 start with DROP ... CASCADE. Re-running them removes the foreign keys
-- that point at their tables (for example production_batch.recipe_version_id).
-- After re-running part1 or part2, always run: part3_reset.sql -> part3_production_postgres.sql.

DROP VIEW     IF EXISTS v_part3_data_checks;
DROP TABLE    IF EXISTS rework;
DROP TABLE    IF EXISTS batch_input;
DROP TABLE    IF EXISTS production_batch;
DROP FUNCTION IF EXISTS trg_rework_validate();
DROP FUNCTION IF EXISTS trg_batch_input_validate();
