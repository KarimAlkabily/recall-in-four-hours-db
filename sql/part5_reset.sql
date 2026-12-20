-- Recall in Four Hours - Part 5: reset (drops ONLY Part 5 objects)
-- Run this, then sql/part5_shipment_postgres.sql, to start Part 5 over.
--
-- There is deliberately no CASCADE. If Part 6 (a quarantine or recall action) still points at
-- shipment or shop, the DROP below fails and nothing of theirs is touched. Drop the later part
-- first (6), then run this file.
--
-- The view and the two functions are dropped first because they depend on the tables. If the table
-- DROP is then refused, only those three are gone: they hold no data, and the Part 5 script
-- recreates them. The four tables are dropped in one statement, so either all four go or none do.

DROP VIEW     IF EXISTS v_part5_data_checks;
DROP FUNCTION IF EXISTS shops_from_lot (INT);
DROP FUNCTION IF EXISTS batches_from_lot (INT);
DROP TABLE    IF EXISTS shipment_pallet, shipment, shop, distributor;
