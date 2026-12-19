-- Recall in Four Hours - Part 3: constraint and trigger tests
-- Run AFTER part1, part2 and part3, from the repository root, WITHOUT ON_ERROR_STOP:
--   psql -d recall -f sql/part3_tests.sql
-- Every "must FAIL" test is expected to print an ERROR. Nothing here changes the sample data:
-- the failing statements insert nothing and the other tests run inside a transaction that is rolled back.

\echo ===== A. Must FAIL: table constraints =====

\echo T1  rework of a batch into itself (CHECK)
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (1, 1, 5.00, '2026-12-10');

\echo T2  negative rework quantity (CHECK)
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (1, 5, -2.00, '2026-12-16');

\echo T3  same lot twice in one batch (UNIQUE)
INSERT INTO batch_input (batch_id, lot_id, quantity) VALUES (1, 2, 10.00);

\echo T4  lot that does not exist (FOREIGN KEY)
INSERT INTO batch_input (batch_id, lot_id, quantity) VALUES (1, 999, 10.00);

\echo T5  recipe version that does not exist (FOREIGN KEY)
INSERT INTO production_batch (batch_code, recipe_version_id, production_date, quantity) VALUES ('PB-X', 999, '2026-12-18', 100.00);

\echo T6  batch quantity of zero (CHECK)
INSERT INTO production_batch (batch_code, recipe_version_id, production_date, quantity) VALUES ('PB-X', 5, '2026-12-18', 0);

\echo ===== B. Must FAIL: rework and quantity triggers =====

\echo T7  rework into an EARLIER batch (PB-006 -> PB-001)
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (6, 1, 1.00, '2026-12-17');

\echo T8  rework_date after the target batch day (PB-001 -> PB-005 on 2026-12-20)
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (1, 5, 1.00, '2026-12-20');

\echo T9  rework date before the source batch day (PB-002 -> PB-005 on 2026-12-11)
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (2, 5, 1.00, '2026-12-11');

\echo T10 more rework out of PB-002 than it made (300 kg made, 5 already given, 300 more)
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (2, 5, 300.00, '2026-12-15');

\echo T11 lot used beyond the kg received (eggs lot 12: 80 kg received, all 80 used)
INSERT INTO batch_input (batch_id, lot_id, quantity) VALUES (3, 12, 1.00);

\echo T12 circular rework X1 -> X2 -> X3 -> X1 (three same-day batches, rolled back)
BEGIN;
INSERT INTO production_batch (batch_id, batch_code, recipe_version_id, production_date, quantity)
    VALUES (91, 'X1', 5, '2026-12-18', 100), (92, 'X2', 5, '2026-12-18', 100), (93, 'X3', 5, '2026-12-18', 100);
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (91, 92, 1.00, '2026-12-18');
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (92, 93, 1.00, '2026-12-18');
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (93, 91, 1.00, '2026-12-18');
ROLLBACK;

\echo T13 lot not received yet on the production day (batch on 2026-11-01, flour lot 7 received 2026-12-05, rolled back)
BEGIN;
INSERT INTO production_batch (batch_id, batch_code, recipe_version_id, production_date, quantity)
    VALUES (94, 'X4', 4, '2026-11-01', 10);
INSERT INTO batch_input (batch_id, lot_id, quantity) VALUES (94, 7, 10.00);
ROLLBACK;

\echo ===== C. Must SUCCEED (rolled back) =====

\echo T14 a valid rework is accepted, then the data check reports that PB-005 quantity is no longer balanced
BEGIN;
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date) VALUES (3, 5, 2.00, '2026-12-16');
SELECT * FROM v_part3_data_checks;
ROLLBACK;

\echo T15 cycle guard of the recursive queries: force a loop X1 -> X2 -> X3 -> X1 (trigger switched off inside a rolled-back
\echo     transaction) and walk it downstream from X1. The walk must stop and list X1, X2, X3 once each.
BEGIN;
INSERT INTO production_batch (batch_id, batch_code, recipe_version_id, production_date, quantity)
    VALUES (91, 'X1', 5, '2026-12-18', 100), (92, 'X2', 5, '2026-12-18', 100), (93, 'X3', 5, '2026-12-18', 100);
ALTER TABLE rework DISABLE TRIGGER rework_validate;
INSERT INTO rework (source_batch_id, target_batch_id, quantity, rework_date)
    VALUES (91, 92, 1.00, '2026-12-18'), (92, 93, 1.00, '2026-12-18'), (93, 91, 1.00, '2026-12-18');
WITH RECURSIVE downstream (batch_id, depth, path) AS (
    SELECT batch_id, 0, ARRAY[batch_id] FROM production_batch WHERE batch_code = 'X1'
    UNION ALL
    SELECT r.target_batch_id, d.depth + 1, d.path || r.target_batch_id
    FROM downstream d
    JOIN rework r ON r.source_batch_id = d.batch_id
    WHERE r.target_batch_id <> ALL (d.path)
)
SELECT pb.batch_code, MIN(d.depth) AS rework_hops
FROM downstream d JOIN production_batch pb ON pb.batch_id = d.batch_id
GROUP BY pb.batch_code ORDER BY rework_hops;
ROLLBACK;

\echo ===== D. Reset script is safe while Part 4 exists (rolled back) =====

\echo T16 a table in Part 4 points at production_batch; part3_reset.sql must refuse to drop it
BEGIN;
CREATE TABLE pack_demo (pack_id INT PRIMARY KEY, batch_id INT REFERENCES production_batch (batch_id));
\i sql/part3_reset.sql
ROLLBACK;

\echo ===== Sample data is unchanged: data checks must return 0 rows =====
SELECT * FROM v_part3_data_checks;
SELECT (SELECT COUNT(*) FROM production_batch) AS batches,
       (SELECT COUNT(*) FROM batch_input)      AS batch_inputs,
       (SELECT COUNT(*) FROM rework)           AS reworks;
