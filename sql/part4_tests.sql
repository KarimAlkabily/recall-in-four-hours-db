-- Recall in Four Hours - Part 4: constraint and trace tests
-- Run AFTER part1, part2, part3 and part4, from the repository root, WITHOUT ON_ERROR_STOP:
--   psql -d recall -f sql/part4_tests.sql
-- Every "must FAIL" test is expected to print an ERROR. Nothing here changes the sample data:
-- the failing statements insert nothing and the other tests run inside a transaction that is rolled back.

\echo ===== A. Must FAIL: table constraints (the nine statements of the Part 4 document) =====

\echo T1  a pack on two pallets (UNIQUE on pallet_pack.pack_id)
INSERT INTO pallet_pack (pallet_id, pack_id) VALUES (5, 1);

\echo T2  duplicate pack code (UNIQUE)
INSERT INTO pack (pack_code, batch_id, product_id, packed_date, best_before_date) VALUES ('PK-000001', 1, 1, '2026-12-11', '2027-08-08');

\echo T3  best-before not after the packed date (CHECK)
INSERT INTO pack (pack_code, batch_id, product_id, packed_date, best_before_date) VALUES ('PK-000901', 1, 1, '2026-12-11', '2026-12-11');

\echo T4  pack from a batch that does not exist (FOREIGN KEY)
INSERT INTO pack (pack_code, batch_id, product_id, packed_date, best_before_date) VALUES ('PK-000902', 99, 1, '2026-12-11', '2027-08-08');

\echo T5  pack of a product that does not exist (FOREIGN KEY)
INSERT INTO pack (pack_code, batch_id, product_id, packed_date, best_before_date) VALUES ('PK-000903', 1, 99, '2026-12-11', '2027-08-08');

\echo T6  pallet_pack row for a pallet that does not exist (FOREIGN KEY)
INSERT INTO pallet_pack (pallet_id, pack_id) VALUES (99, 20);

\echo T7  product with zero shelf life (CHECK)
INSERT INTO product (sku_code, product_name, recipe_id, net_weight_g, shelf_life_days) VALUES ('BIS-ZERO', 'Bad product', 1, 200, 0);

\echo T8  product of a recipe that does not exist (FOREIGN KEY)
INSERT INTO product (sku_code, product_name, recipe_id, net_weight_g, shelf_life_days) VALUES ('BIS-NORECIPE', 'Bad product', 99, 200, 30);

\echo T9  deleting a pack that stands on a pallet (FOREIGN KEY, no ON DELETE CASCADE)
DELETE FROM pack WHERE pack_id = 1;

\echo ===== B. Must FAIL: the rest of the keys, added in review =====

\echo T10 product with zero net weight (CHECK)
INSERT INTO product (sku_code, product_name, recipe_id, net_weight_g, shelf_life_days) VALUES ('BIS-ZEROG', 'Bad product', 1, 0, 30);

\echo T11 duplicate SKU code (UNIQUE)
INSERT INTO product (sku_code, product_name, recipe_id, net_weight_g, shelf_life_days) VALUES ('BIS-CCC-200', 'Second product with the same code', 2, 200, 240);

\echo T12 duplicate pallet code (UNIQUE)
INSERT INTO pallet (pallet_code, built_date) VALUES ('PAL-2026-0001', '2026-12-20');

\echo T13 a pack with no batch at all (NOT NULL)
INSERT INTO pack (pack_code, batch_id, product_id, packed_date, best_before_date) VALUES ('PK-000905', NULL, 1, '2026-12-11', '2027-08-08');

\echo T14 moving a pack to a batch that does not exist (FOREIGN KEY on UPDATE)
UPDATE pack SET batch_id = 99 WHERE pack_id = 1;

\echo T15 deleting a pallet that still holds packs (FOREIGN KEY, no ON DELETE CASCADE)
DELETE FROM pallet WHERE pallet_id = 1;

\echo T16 deleting a product that still has packs (FOREIGN KEY, no ON DELETE CASCADE)
DELETE FROM product WHERE product_id = 1;

\echo ===== C. Must be ACCEPTED, then reported by v_part4_data_checks (rolled back) =====

\echo T17 a cracker pack made from a cookie batch, on a pallet built before the pack was packed.
\echo     A CHECK cannot see another table, so both rules are reported by the view instead of refused.
BEGIN;
INSERT INTO pack (pack_code, batch_id, product_id, packed_date, best_before_date) VALUES ('PK-000904', 1, 4, '2026-12-11', '2027-12-11');
INSERT INTO pallet (pallet_id, pallet_code, built_date) VALUES (900, 'PAL-2026-0900', '2026-01-01');
INSERT INTO pallet_pack (pallet_id, pack_id) VALUES (900, (SELECT pack_id FROM pack WHERE pack_code = 'PK-000904'));
SELECT * FROM v_part4_data_checks;
ROLLBACK;

\echo ===== D. The two traces =====

\echo T18 forward trace of lot 2 (Wheat flour NM-1115): 3 batches, 9 pallets, 20 packs, 1 affected pack with no pallet
WITH RECURSIVE affected_batch (batch_id) AS (
    SELECT bi.batch_id FROM batch_input bi WHERE bi.lot_id = 2
    UNION
    SELECT r.target_batch_id FROM rework r JOIN affected_batch a ON r.source_batch_id = a.batch_id
)
SELECT (SELECT COUNT(*) FROM affected_batch)                        AS affected_batches,
       (SELECT COUNT(DISTINCT pp.pallet_id)
        FROM   affected_batch ab
        JOIN   pack pk        ON pk.batch_id = ab.batch_id
        JOIN   pallet_pack pp ON pp.pack_id  = pk.pack_id)          AS pallets,
       (SELECT COUNT(*)
        FROM   affected_batch ab
        JOIN   pack pk ON pk.batch_id = ab.batch_id)                AS affected_packs,
       (SELECT COUNT(*)
        FROM   affected_batch ab
        JOIN   pack pk        ON pk.batch_id = ab.batch_id
        LEFT   JOIN pallet_pack pp ON pp.pack_id = pk.pack_id
        WHERE  pp.pallet_pack_id IS NULL)                           AS packs_with_no_pallet;

\echo T19 backward trace of PK-000023: 14 lots, 8 of them from its own batch (0 rework steps)
WITH RECURSIVE source_batch (batch_id, depth, path) AS (
    SELECT pk.batch_id, 0, ARRAY[pk.batch_id] FROM pack pk WHERE pk.pack_code = 'PK-000023'
    UNION ALL
    SELECT r.source_batch_id, s.depth + 1, s.path || r.source_batch_id
    FROM   rework r JOIN source_batch s ON r.target_batch_id = s.batch_id
    WHERE  r.source_batch_id <> ALL (s.path)
)
SELECT COUNT(DISTINCT bi.lot_id)                              AS lots,
       COUNT(DISTINCT bi.lot_id) FILTER (WHERE s.depth = 0)   AS lots_from_own_batch,
       MAX(s.depth)                                           AS deepest_rework_steps
FROM   source_batch s
JOIN   batch_input bi ON bi.batch_id = s.batch_id;

\echo T20 a rework chain of any length is followed to the end (14 extra hops, rolled back).
\echo     A depth-capped trace returns no rows here; the path-array guard returns all 14 lots.
BEGIN;
INSERT INTO production_batch (batch_id, batch_code, recipe_version_id, production_date, quantity)
SELECT 200 + g, 'PB-' || lpad((6 + g)::text, 3, '0'), 5, DATE '2026-12-17' + g, 1.00 FROM generate_series(1, 14) g;
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date)
SELECT CASE WHEN g = 1 THEN 6 ELSE 200 + g - 1 END, 200 + g, 1.00, DATE '2026-12-17' + g FROM generate_series(1, 14) g;
INSERT INTO pack (pack_code, batch_id, product_id, packed_date, best_before_date) VALUES ('PK-000999', 214, 1, '2027-01-01', '2027-09-01');
WITH RECURSIVE source_batch (batch_id, depth, path) AS (
    SELECT pk.batch_id, 0, ARRAY[pk.batch_id] FROM pack pk WHERE pk.pack_code = 'PK-000999'
    UNION ALL
    SELECT r.source_batch_id, s.depth + 1, s.path || r.source_batch_id
    FROM   rework r JOIN source_batch s ON r.target_batch_id = s.batch_id
    WHERE  r.source_batch_id <> ALL (s.path)
)
SELECT COUNT(DISTINCT bi.lot_id) AS lots_at_the_far_end, MAX(s.depth) AS deepest_path_steps
FROM   source_batch s JOIN batch_input bi ON bi.batch_id = s.batch_id;
ROLLBACK;

\echo T21 cycle guard of the backward trace: force a loop X1 -> X2 -> X3 -> X1 and PB-006 -> X3
\echo     (trigger switched off inside a rolled-back transaction). The walk must stop and list each batch once.
BEGIN;
INSERT INTO production_batch (batch_id, batch_code, recipe_version_id, production_date, quantity)
    VALUES (301, 'X1', 5, '2026-12-18', 100), (302, 'X2', 5, '2026-12-18', 100), (303, 'X3', 5, '2026-12-18', 100);
ALTER TABLE rework DISABLE TRIGGER rework_validate;
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date)
    VALUES (301, 302, 1.00, '2026-12-18'), (302, 303, 1.00, '2026-12-18'),
           (303, 301, 1.00, '2026-12-18'), (303, 6, 1.00, '2026-12-18');
WITH RECURSIVE source_batch (batch_id, depth, path) AS (
    SELECT 6, 0, ARRAY[6]
    UNION ALL
    SELECT r.source_batch_id, s.depth + 1, s.path || r.source_batch_id
    FROM   rework r JOIN source_batch s ON r.target_batch_id = s.batch_id
    WHERE  r.source_batch_id <> ALL (s.path)
)
SELECT batch_id, MIN(depth) AS rework_steps FROM source_batch GROUP BY batch_id ORDER BY rework_steps, batch_id;
ROLLBACK;

\echo ===== E. Reset script is safe while a later part exists (rolled back) =====

\echo T22 a Part 5 table points at pallet; part4_reset.sql must refuse to drop pallet and change nothing
BEGIN;
CREATE TABLE shipment_pallet (shipment_pallet_id INT PRIMARY KEY, pallet_id INT REFERENCES pallet (pallet_id));
\i sql/part4_reset.sql
ROLLBACK;

\echo ===== Sample data is unchanged: data checks must return 0 rows =====
SELECT * FROM v_part4_data_checks;
SELECT (SELECT COUNT(*) FROM product)     AS products,
       (SELECT COUNT(*) FROM pack)        AS packs,
       (SELECT COUNT(*) FROM pallet)      AS pallets,
       (SELECT COUNT(*) FROM pallet_pack) AS pallet_packs;
