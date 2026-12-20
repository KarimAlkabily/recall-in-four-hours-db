-- Recall in Four Hours - Part 6: reset (drops ONLY Part 6 objects)
-- Run this, then sql/part6_recall_postgres.sql, to start Part 6 over.
--
-- There is deliberately no CASCADE, the same as the other reset scripts. Part 6 is the last part, so
-- nothing points at its tables today; if a later addition does, the DROP below fails instead of
-- silently deleting that foreign key.
--
-- Order matters: the view and the triggers depend on the tables and functions, so they go first.
-- Two of the triggers sit on other parts' tables (batch_input from Part 3, shipment_pallet from
-- Part 5); they are dropped by name, and only if that table still exists, so Parts 3 and 5 are left
-- exactly as their own scripts made them. The three tables are dropped in one statement, so either
-- all three go or none do.
--
-- Note: ingredient_lot.status (Part 1) is not rolled back. The Part 6 sample data matches the
-- statuses Part 1 loads, so after a reset they are still the Part 1 values.

DROP VIEW IF EXISTS v_part6_data_checks;

DO $$
BEGIN
    IF to_regclass('public.batch_input') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS batch_input_validate_quarantine ON batch_input;
    END IF;
    IF to_regclass('public.shipment_pallet') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS shipment_pallet_validate_recall ON shipment_pallet;
    END IF;
    IF to_regclass('public.quarantine_action') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS quarantine_action_sync     ON quarantine_action;
        DROP TRIGGER IF EXISTS quarantine_action_validate ON quarantine_action;
    END IF;
    IF to_regclass('public.recall_action') IS NOT NULL THEN
        DROP TRIGGER IF EXISTS recall_action_validate ON recall_action;
    END IF;
END $$;

DROP FUNCTION IF EXISTS trg_batch_input_quarantine_guard ();
DROP FUNCTION IF EXISTS trg_shipment_pallet_recall_guard ();
DROP FUNCTION IF EXISTS trg_quarantine_action_sync ();
DROP FUNCTION IF EXISTS trg_quarantine_action_validate ();
DROP FUNCTION IF EXISTS trg_recall_action_validate ();
DROP TABLE    IF EXISTS recall_notice, recall_action, quarantine_action;
DROP FUNCTION IF EXISTS recall_scope (INT);
