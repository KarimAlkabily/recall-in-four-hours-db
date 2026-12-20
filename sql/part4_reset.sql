-- Recall in Four Hours - Part 4: reset (drops ONLY Part 4 objects)
-- Run this, then sql/part4_packs_postgres.sql, to start Part 4 over.
-- No CASCADE on purpose: if Part 5 (shipment_pallet.pallet_id) still points at pallet, the DROP fails
-- and nothing of theirs is touched. Drop the later parts first (6 -> 5), then run this file.
--
-- The four tables are dropped in ONE statement, so the whole drop is refused together. With one
-- statement per table, pallet_pack and pack were already gone by the time the error appeared on
-- pallet, which left the database half dismantled.
DROP VIEW  IF EXISTS v_part4_data_checks;
DROP TABLE IF EXISTS pallet_pack, pack, pallet, product;
