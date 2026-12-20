-- Recall in Four Hours - Part 6: constraint, trigger, data-check and recall tests
-- Run AFTER part1 to part6, from the repository root, WITHOUT ON_ERROR_STOP:
--   psql -d recall -f sql/part6_tests.sql
-- Every "must FAIL" test is expected to print an ERROR. Nothing here changes the sample data: the
-- failing statements change nothing, and the statements that do change data run inside a
-- transaction that is rolled back.

\echo ===== A. Must FAIL: table constraints =====

\echo T1  a quarantine released before it started (CHECK released_on >= started_on)
INSERT INTO quarantine_action (lot_id, started_on, released_on, outcome, reason, placed_by)
VALUES (7, '2026-12-10', '2026-12-09', 'released', 'test', 'test');

\echo T2  a quarantine marked open that has a release date (CHECK open = no release date)
INSERT INTO quarantine_action (lot_id, started_on, released_on, outcome, reason, placed_by)
VALUES (7, '2026-12-10', '2026-12-11', 'open', 'test', 'test');

\echo T3  a quarantine with an outcome outside the list (CHECK)
INSERT INTO quarantine_action (lot_id, started_on, released_on, outcome, reason, placed_by)
VALUES (7, '2026-12-10', '2026-12-11', 'destroyed', 'test', 'test');

\echo T4  a second open quarantine on lot 2 (partial UNIQUE index: one open quarantine per lot)
INSERT INTO quarantine_action (lot_id, started_on, reason, placed_by)
VALUES (2, '2026-12-20', 'test', 'test');

\echo T5  a quarantine on a lot that does not exist (FOREIGN KEY)
INSERT INTO quarantine_action (lot_id, started_on, reason, placed_by)
VALUES (999, '2026-12-20', 'test', 'test');

\echo T6  a recall from a customer complaint that names no pack (CHECK complaint = pack given)
INSERT INTO recall_action (recall_code, lot_id, source, opened_at, reason, opened_by)
VALUES ('RC-TEST-1', 7, 'customer_complaint', '2026-12-20 12:00', 'test', 'test');

\echo T7  a recall from a supplier notice that names a complaint pack (CHECK, the other direction)
INSERT INTO recall_action (recall_code, lot_id, source, complaint_pack_id, opened_at, reason, opened_by)
VALUES ('RC-TEST-2', 7, 'supplier_notice', 23, '2026-12-20 12:00', 'test', 'test');

\echo T8  a recall code that already exists (UNIQUE)
INSERT INTO recall_action (recall_code, lot_id, source, opened_at, reason, opened_by)
VALUES ('RC-2026-002', 7, 'internal_test', '2026-12-20 12:00', 'test', 'test');

\echo T9  a recall closed before it was opened (CHECK closed_at >= opened_at)
INSERT INTO recall_action (recall_code, lot_id, source, opened_at, closed_at, reason, opened_by)
VALUES ('RC-TEST-3', 7, 'internal_test', '2026-12-20 12:00', '2026-12-20 11:00', 'test', 'test');

\echo T10 a second notice to the same distributor about the same shop in one recall (UNIQUE)
INSERT INTO recall_notice (recall_action_id, distributor_id, shop_id, notified_at, channel)
VALUES (2, 1, 2, '2026-12-19 16:00', 'phone');

\echo T11 a notice acknowledged before it was sent (CHECK)
INSERT INTO recall_notice (recall_action_id, distributor_id, shop_id, notified_at, channel, acknowledged_at)
VALUES (2, 2, 2, '2026-12-19 16:00', 'phone', '2026-12-19 15:00');

\echo T12 a notice sent through a channel outside the list (CHECK)
INSERT INTO recall_notice (recall_action_id, distributor_id, shop_id, notified_at, channel)
VALUES (2, 2, 2, '2026-12-19 16:00', 'fax');

\echo T13 a negative number of packs returned (CHECK)
INSERT INTO recall_notice (recall_action_id, distributor_id, shop_id, notified_at, channel, packs_returned)
VALUES (2, 2, 2, '2026-12-19 16:00', 'phone', -1);

\echo ===== B. Must FAIL: the triggers =====

\echo T14 deleting a quarantine (trigger quarantine_action_validate: history is never deleted)
DELETE FROM quarantine_action WHERE quarantine_action_id = 3;

\echo T15 moving an open quarantine to another lot (trigger: only the closing columns may change)
UPDATE quarantine_action SET lot_id = 7 WHERE quarantine_action_id = 3;

\echo T16 changing a quarantine that is already closed (trigger: a closed quarantine is frozen)
UPDATE quarantine_action SET outcome = 'rejected' WHERE quarantine_action_id = 1;

\echo T17 deleting a recall (trigger recall_action_validate)
DELETE FROM recall_action WHERE recall_code = 'RC-2026-002';

\echo T18 closing RC-2026-002 while distributor 2 / shop 2 has not been told (trigger)
UPDATE recall_action SET closed_at = '2026-12-20 17:00' WHERE recall_code = 'RC-2026-002';

\echo T19 changing a recall that is already closed (trigger: RC-2026-001 is frozen)
UPDATE recall_action SET notes = 'edited later' WHERE recall_code = 'RC-2026-001';

\echo T20 putting lot 4 into PB-005 (made 2026-12-16), lot 4 is in quarantine since 2026-11-26
\echo     (trigger batch_input_validate_quarantine on the Part 3 table batch_input)
INSERT INTO batch_input (batch_id, lot_id, quantity) VALUES (5, 4, 1.00);

\echo T21 putting lot 17 into PB-005 (made 2026-12-16), lot 17 was rejected on 2026-11-14
\echo     (same trigger: a rejected lot stays blocked after its quarantine is closed)
INSERT INTO batch_input (batch_id, lot_id, quantity) VALUES (5, 17, 1.00);

\echo T22 shipping pallet 12, which holds packs under open recall RC-2026-002
\echo     (trigger shipment_pallet_validate_recall on the Part 5 table shipment_pallet)
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id) VALUES (12, 5, 1);

\echo ===== C. Must be ACCEPTED (rolled back) =====

\echo T23 the lot status follows the quarantine history: open -> quarantined, released -> available,
\echo     a new quarantine closed as rejected -> rejected (lot 7 starts as available)
BEGIN;
INSERT INTO quarantine_action (lot_id, started_on, reason, placed_by) VALUES (7, '2026-12-20', 'test', 'test');
SELECT lot_id, status AS after_open FROM ingredient_lot WHERE lot_id = 7;
UPDATE quarantine_action SET released_on = '2026-12-21', outcome = 'released'
WHERE lot_id = 7 AND released_on IS NULL;
SELECT lot_id, status AS after_release FROM ingredient_lot WHERE lot_id = 7;
INSERT INTO quarantine_action (lot_id, started_on, reason, placed_by) VALUES (7, '2026-12-22', 'test 2', 'test');
UPDATE quarantine_action SET released_on = '2026-12-23', outcome = 'rejected'
WHERE lot_id = 7 AND released_on IS NULL;
SELECT lot_id, status AS after_reject FROM ingredient_lot WHERE lot_id = 7;
ROLLBACK;

\echo T24 a consumed lot can be quarantined and released, and stays consumed: the history is kept,
\echo     the status is not turned into available (lot 9 is consumed)
BEGIN;
INSERT INTO quarantine_action (lot_id, started_on, reason, placed_by) VALUES (9, '2026-12-20', 'test', 'test');
UPDATE quarantine_action SET released_on = '2026-12-21', outcome = 'released' WHERE lot_id = 9;
SELECT lot_id, status AS after_release FROM ingredient_lot WHERE lot_id = 9;
SELECT COUNT(*) AS problems FROM v_part6_data_checks;
ROLLBACK;

\echo T25 a lot whose quarantine was RELEASED before the batch day can be used: lot 13 (held
\echo     2026-12-08 to 2026-12-09) into PB-004 (made 2026-12-14)
BEGIN;
INSERT INTO batch_input (batch_id, lot_id, quantity) VALUES (4, 13, 1.00);
SELECT batch_id, lot_id, quantity FROM batch_input WHERE batch_id = 4 AND lot_id = 13;
ROLLBACK;

\echo T26 the missing notice is sent, then RC-2026-002 can be closed; once it is closed, pallet 12
\echo     is no longer blocked by the shipping guard
BEGIN;
INSERT INTO recall_notice (recall_action_id, distributor_id, shop_id, notified_at, channel)
VALUES (2, 2, 2, '2026-12-20 16:00', 'phone');
UPDATE recall_action SET closed_at = '2026-12-20 17:00' WHERE recall_code = 'RC-2026-002';
UPDATE recall_action SET closed_at = '2026-12-20 17:30' WHERE recall_code = 'RC-2026-003';
SELECT recall_code, closed_at FROM recall_action ORDER BY recall_code;
INSERT INTO shipment_pallet (pallet_id, shipment_id, shop_id) VALUES (12, 5, 1);
SELECT pallet_id, shipment_id, shop_id FROM shipment_pallet WHERE pallet_id = 12;
ROLLBACK;

\echo T27 an UPDATE of a shipped, affected pallet that moves nothing is allowed (the guard is on
\echo     moves, the same as the Part 5 trigger)
UPDATE shipment_pallet SET shop_id = shop_id WHERE pallet_id = 13;

\echo T28 rows a CHECK cannot see are accepted and reported by v_part6_data_checks:
\echo     a quarantine dated before its lot arrived, a precautionary notice to a shop the lot never
\echo     reached, and more packs returned than were delivered
BEGIN;
INSERT INTO quarantine_action (lot_id, started_on, released_on, outcome, reason, placed_by)
VALUES (14, '2026-01-01', '2026-01-02', 'released', 'test', 'test');
INSERT INTO recall_notice (recall_action_id, distributor_id, shop_id, notified_at, channel)
VALUES (2, 4, 1, '2026-12-19 16:00', 'email');
UPDATE recall_notice SET packs_returned = 99 WHERE recall_notice_id = 2;
SELECT * FROM v_part6_data_checks ORDER BY problem, detail;
ROLLBACK;

\echo ===== D. The recall queries =====

\echo T29 four-hour report for lot 2: 20 affected packs, 17 at 4 shops through 5 distributor/shop
\echo     pairs, 3 still in the factory (2 on pallet 12, 1 on no pallet)
SELECT COUNT(*)                                                   AS affected_packs,
       COUNT(*) FILTER (WHERE where_now = 'at shop')              AS at_shops,
       COUNT(DISTINCT shop_id)                                    AS shops,
       COUNT(DISTINCT (distributor_id, shop_id)) FILTER (WHERE where_now = 'at shop') AS pairs,
       COUNT(*) FILTER (WHERE where_now = 'pallet in factory')    AS on_factory_pallet,
       COUNT(*) FILTER (WHERE where_now = 'not on a pallet')      AS on_no_pallet
FROM   recall_scope(2);

\echo T30 the same report agrees with Part 5 Q1 shop by shop (no rows = no disagreement)
(SELECT shop_id, COUNT(*) FROM recall_scope(2) WHERE where_now = 'at shop' GROUP BY shop_id
 EXCEPT
 SELECT sp.shop_id, COUNT(*)
 FROM   batches_from_lot(2) b
 JOIN   pack p ON p.batch_id = b.batch_id
 JOIN   pallet_pack pp ON pp.pack_id = p.pack_id
 JOIN   shipment_pallet sp ON sp.pallet_id = pp.pallet_id
 GROUP BY sp.shop_id);

\echo T31 a lot that was never used (lot 1) and one never packed (lot 18) give an empty report
SELECT (SELECT COUNT(*) FROM recall_scope(1))  AS lot_1_packs,
       (SELECT COUNT(*) FROM recall_scope(18)) AS lot_18_packs;

\echo ===== E. Reset script is safe while a later table points at Part 6 (rolled back) =====

\echo T32 a table points at recall_action; part6_reset.sql must refuse to drop it and change nothing
BEGIN;
CREATE TABLE recall_cost (recall_cost_id INT PRIMARY KEY, recall_action_id INT REFERENCES recall_action (recall_action_id));
\i sql/part6_reset.sql
ROLLBACK;

\echo ===== Sample data is unchanged: data checks must return 0 rows =====
SELECT * FROM v_part6_data_checks;
SELECT (SELECT COUNT(*) FROM quarantine_action) AS quarantine_actions,
       (SELECT COUNT(*) FROM recall_action)     AS recall_actions,
       (SELECT COUNT(*) FROM recall_notice)     AS recall_notices,
       (SELECT string_agg(lot_id || '=' || status, ', ' ORDER BY lot_id)
        FROM ingredient_lot WHERE lot_id IN (2, 4, 7, 11, 13, 17, 18)) AS lot_statuses;
