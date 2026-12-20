-- Recall in Four Hours - Part 5: constraint, trigger, data-check and recall tests
-- Run AFTER part1 to part5, from the repository root, WITHOUT ON_ERROR_STOP:
--   psql -d recall -f sql/part5_tests.sql
-- Every "must FAIL" test is expected to print an ERROR. Nothing here changes the sample data: the
-- failing statements insert nothing, and the statements that do insert run inside a transaction
-- that is rolled back.

\echo ===== A. Must FAIL: table constraints =====

\echo T1  the same pallet in a second shipment (PRIMARY KEY on shipment_pallet.pallet_id)
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id) VALUES (3, 2, 1);

\echo T2  a shipment with no distributor (NOT NULL)
INSERT INTO shipment (distributor_id, shipment_date) VALUES (NULL, '2026-12-21');

\echo T3  a shipment with no date (NOT NULL)
INSERT INTO shipment (distributor_id) VALUES (1);

\echo T4  a shipment for a distributor that does not exist (FOREIGN KEY)
INSERT INTO shipment (distributor_id, shipment_date) VALUES (99, '2026-12-21');

\echo T5  the same shop name at the same location twice (UNIQUE (name, location))
INSERT INTO shop (name, location) VALUES ('Carrefour', 'City Stars, Nasr City');

\echo T6  a distributor whose name already exists (UNIQUE)
INSERT INTO distributor (name) VALUES ('Canal Trading Co');

\echo T7  a shipment_pallet row for a pallet that does not exist (FOREIGN KEY)
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id) VALUES (999, 1, 1);

\echo T8  a shipment_pallet row for a shipment that does not exist (FOREIGN KEY)
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id) VALUES (12, 999, 1);

\echo T9  a shipment_pallet row for a shop that does not exist (FOREIGN KEY)
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id) VALUES (12, 1, 999);

\echo T10 a shipment_pallet row with no shop (NOT NULL)
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id) VALUES (12, 1, NULL);

\echo T11 deleting a shipment that still has pallets (FOREIGN KEY, no ON DELETE CASCADE)
DELETE FROM shipment WHERE shipment_id = 1;

\echo ===== B. Must FAIL: the trigger, on a pallet whose load has already left =====
\echo     Shipment 1 is dated 2026-12-13, so pallet 3 has left and its row is fixed.

\echo T12 moving a delivered pallet to another shipment (trigger shipment_pallet_validate)
UPDATE shipment_pallet SET shipment_id = 2 WHERE pallet_id = 3;

\echo T13 moving a delivered pallet to another shop (trigger)
UPDATE shipment_pallet SET shop_id = 1 WHERE pallet_id = 3;

\echo T14 taking a delivered pallet off its shipment (trigger, DELETE)
DELETE FROM shipment_pallet WHERE pallet_id = 3;

\echo T14b moving a pallet that has not left onto a load that has already left (trigger, rolled back)
\echo      pallet 12 is planned on a future load, then moved onto shipment 1 (2026-12-13)
BEGIN;
INSERT INTO shipment (distributor_id, shipment_date) VALUES (4, CURRENT_DATE + 30);
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id)
SELECT 12, shipment_id, 1 FROM shipment WHERE distributor_id = 4 AND shipment_date = CURRENT_DATE + 30;
UPDATE shipment_pallet SET shipment_id = 1 WHERE pallet_id = 12;
ROLLBACK;

\echo ===== C. Must be ACCEPTED, then reported by v_part5_data_checks (rolled back) =====

\echo T15 a pallet can still be re-planned while its load has not left: a shipment dated in the
\echo     future, moved to another future shipment, is allowed (rolled back)
BEGIN;
INSERT INTO shipment (distributor_id, shipment_date) VALUES (4, CURRENT_DATE + 30), (4, CURRENT_DATE + 40);
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id)
SELECT 12, shipment_id, 1 FROM shipment WHERE distributor_id = 4 AND shipment_date = CURRENT_DATE + 30;
UPDATE shipment_pallet
SET shipment_id = (SELECT shipment_id FROM shipment WHERE distributor_id = 4 AND shipment_date = CURRENT_DATE + 40)
WHERE pallet_id = 12;
SELECT pallet_id, shipment_id, shop_id FROM shipment_pallet WHERE pallet_id = 12;
ROLLBACK;

\echo T16 an UPDATE that does not move the pallet or change its shop is allowed even after delivery
\echo     (the trigger guards the move, not the row)
UPDATE shipment_pallet SET shipment_id = shipment_id, shop_id = shop_id WHERE pallet_id = 3;

\echo T17 a shipment dated before the pallet was built, an empty pallet shipped, and a shipment with
\echo     no pallets. A CHECK cannot see another table, so these are reported by the view instead.
BEGIN;
INSERT INTO shipment (distributor_id, shipment_date) VALUES (4, '2026-01-01'), (4, '2026-12-21');
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id)
SELECT 12, shipment_id, 1 FROM shipment WHERE distributor_id = 4 AND shipment_date = '2026-01-01'
UNION ALL
SELECT 14, shipment_id, 2 FROM shipment WHERE distributor_id = 4 AND shipment_date = '2026-01-01';
SELECT * FROM v_part5_data_checks ORDER BY problem, detail;
ROLLBACK;

\echo ===== D. The recall queries =====

\echo T18 shops that hold packs from lot 2: 4 shops, 17 packs in total
SELECT COUNT(*) AS shops, SUM(affected_packs) AS affected_packs FROM (
    SELECT s.shop_id, COUNT(*) AS affected_packs
    FROM   batches_from_lot(2) b
    JOIN   pack            p  ON p.batch_id   = b.batch_id
    JOIN   pallet_pack     pp ON pp.pack_id   = p.pack_id
    JOIN   shipment_pallet sp ON sp.pallet_id = pp.pallet_id
    JOIN   shop            s  ON s.shop_id    = sp.shop_id
    GROUP BY s.shop_id
) q;

\echo T19 pallets only partly affected by lot 7: 1 pallet, 2 packs, 1 of them affected
WITH affected AS (
    SELECT pp.pallet_id, COUNT(*) AS affected_packs
    FROM   batches_from_lot(7) b
    JOIN   pack        pk ON pk.batch_id = b.batch_id
    JOIN   pallet_pack pp ON pp.pack_id  = pk.pack_id
    GROUP BY pp.pallet_id
), on_pallet AS (
    SELECT pallet_id, COUNT(*) AS packs_on_pallet FROM pallet_pack GROUP BY pallet_id
)
SELECT COUNT(*) AS partly_affected_pallets,
       SUM(a.affected_packs)                      AS affected_packs,
       SUM(op.packs_on_pallet - a.affected_packs) AS clean_packs
FROM   pallet pl
JOIN   on_pallet op ON op.pallet_id = pl.pallet_id
JOIN   affected  a  ON a.pallet_id  = pl.pallet_id
WHERE  a.affected_packs < op.packs_on_pallet;

\echo T20 the same query for lot 2 returns no rows: every pallet built from its batches is wholly affected
WITH affected AS (
    SELECT pp.pallet_id, COUNT(*) AS affected_packs
    FROM   batches_from_lot(2) b
    JOIN   pack        pk ON pk.batch_id = b.batch_id
    JOIN   pallet_pack pp ON pp.pack_id  = pk.pack_id
    GROUP BY pp.pallet_id
), on_pallet AS (
    SELECT pallet_id, COUNT(*) AS packs_on_pallet FROM pallet_pack GROUP BY pallet_id
)
SELECT COUNT(*) AS partly_affected_pallets
FROM   pallet pl
JOIN   on_pallet op ON op.pallet_id = pl.pallet_id
JOIN   affected  a  ON a.pallet_id  = pl.pallet_id
WHERE  a.affected_packs < op.packs_on_pallet;

\echo T21 pallets that never left the factory: 2 (12 holds two packs, 14 is empty)
SELECT COUNT(*) AS pallets_never_shipped,
       COUNT(*) FILTER (WHERE EXISTS (SELECT 1 FROM pallet_pack pp WHERE pp.pallet_id = pl.pallet_id)) AS with_packs
FROM   pallet pl
LEFT   JOIN shipment_pallet sp ON sp.pallet_id = pl.pallet_id
WHERE  sp.pallet_id IS NULL;

\echo T22 a lot that reached no shop: lot 18 went into a batch that was never packed
SELECT COUNT(*) AS shops FROM shops_from_lot(18);

\echo T23 lot 2 reached 3 batches (PB-005 and PB-006 only through rework) and 9 pallets
SELECT COUNT(*) AS batches FROM batches_from_lot(2);
SELECT COUNT(DISTINCT sp.pallet_id) AS pallets
FROM   batches_from_lot(2) b
JOIN   pack            p  ON p.batch_id   = b.batch_id
JOIN   pallet_pack     pp ON pp.pack_id   = p.pack_id
JOIN   shipment_pallet sp ON sp.pallet_id = pp.pallet_id;

\echo ===== E. Reset script is safe while a later part exists (rolled back) =====

\echo T24 a Part 6 table points at shipment; part5_reset.sql must refuse to drop it and change nothing
BEGIN;
CREATE TABLE quarantine_action (action_id INT PRIMARY KEY, shipment_id INT REFERENCES shipment (shipment_id));
\i sql/part5_reset.sql
ROLLBACK;

\echo ===== Sample data is unchanged: data checks must return 0 rows =====
SELECT * FROM v_part5_data_checks;
SELECT (SELECT COUNT(*) FROM shop)            AS shops,
       (SELECT COUNT(*) FROM distributor)     AS distributors,
       (SELECT COUNT(*) FROM shipment)        AS shipments,
       (SELECT COUNT(*) FROM shipment_pallet) AS shipment_pallets;
