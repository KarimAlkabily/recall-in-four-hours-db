-- Recall in Four Hours - Part 5: reset (drops ONLY Part 5 objects)
-- Run this, then sql/part5_shipment_postgres.sql, to start Part 5 over.
--
-- There is deliberately no CASCADE. If Part 6 (a quarantine or recall action) still points at
-- shipment or shop, the DROP below fails and nothing of theirs is touched. Drop the later part
-- first (6), then run this file.
--
-- Order matters: the view, the trigger and the functions depend on the tables, so they go first.
-- The trigger belongs to shipment_pallet, so it is dropped on its own before its function; the guard
-- only keeps a second run of this file quiet. If the table DROP is then refused, only the view, the
-- trigger and the two functions are gone: they hold no data, and the Part 5 script recreates them.
-- The four tables are dropped in one statement, so either all four go or none do.

DROP VIEW IF EXISTS v_part5_data_checks;

DO $$
BEGIN
    IF to_regclass('public.shipment_pallet') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS shipment_pallet_validate ON shipment_pallet;
    END IF;
END $$;

DROP FUNCTION IF EXISTS trg_shipment_pallet_validate ();
DROP FUNCTION IF EXISTS shops_from_lot (INT);
DROP FUNCTION IF EXISTS batches_from_lot (INT);
DROP TABLE    IF EXISTS shipment_pallet, shipment, shop, distributor;
