-- ============================================================================
-- Change-request rehearsal (Member 6, discussion preparation)
--
-- Practice for the brief's rule 2: "At the discussion the instructor adds one
-- new business rule. Your team must say which entity classes, relationships
-- and tables change, before touching the database."
--
-- The rule practised here:
--   "Not every recall is equally urgent. A class 1 recall (risk of serious
--    harm) must reach every shop in 4 hours, class 2 in 24 hours, and
--    class 3 in 72 hours."
--
-- What changes, BEFORE touching the database:
--   * New entity class RECALL_SEVERITY: one row per class, with its deadline.
--     The deadline depends on the class, not on the recall, so storing the
--     hours on recall_action would be a transitive dependency
--     (recall -> class -> hours) and break 3NF.
--   * New relationship: each recall must have exactly one severity class;
--     each class may be given to one or more recalls.
--   * recall_action gets a foreign key, severity_class. Existing recalls
--     become class 1, which is the four-hour rule we had before.
--   * Queries that use "+ INTERVAL '4 hours'" (Part 6 Q3, Q4 and Q5) read
--     the deadline from the class instead.
--   * Nothing changes in Parts 1 to 5, in recall_notice or in recall_scope.
--
-- Run it on the full six-part database. It runs inside a transaction and
-- ends with ROLLBACK, so the database is left exactly as it was:
--   psql -d recall -f docs/change_request_practice.sql
-- ============================================================================

BEGIN;

CREATE TABLE recall_severity (
    severity_class        INT          PRIMARY KEY,
    description           VARCHAR(100) NOT NULL,
    notice_deadline_hours INT          NOT NULL,
    CHECK (severity_class IN (1, 2, 3)),
    CHECK (notice_deadline_hours > 0)
);

INSERT INTO recall_severity (severity_class, description, notice_deadline_hours) VALUES
    (1, 'Risk of serious harm',              4),
    (2, 'Possible temporary harm',          24),
    (3, 'Not likely to cause harm (labels)', 72);

-- Existing recalls keep the four-hour rule they were opened under.
-- Adding a column fires no trigger, so the closed recall RC-2026-001 is allowed
-- to receive the default, the way it would in a real migration.
ALTER TABLE recall_action
    ADD COLUMN severity_class INT NOT NULL DEFAULT 1
        REFERENCES recall_severity (severity_class);

-- Reclassify the complaint recall (an open one) as class 2. Part 6's trigger
-- allows this, because severity is not one of the facts it protects; whether
-- a recall may be reclassified after it is opened is a question for the client.
UPDATE recall_action SET severity_class = 2 WHERE recall_code = 'RC-2026-003';

\echo '--- Part 6 Q5 rewritten: the deadline now comes from the severity class'
SELECT r.recall_code,
       r.severity_class,
       d.name   AS distributor,
       s.name || ' (' || s.location || ')' AS shop,
       n.notified_at,
       r.opened_at + make_interval(hours => sv.notice_deadline_hours) AS deadline,
       n.notified_at <= r.opened_at + make_interval(hours => sv.notice_deadline_hours) AS in_time
FROM recall_notice   n
JOIN recall_action   r  ON r.recall_action_id = n.recall_action_id
JOIN recall_severity sv ON sv.severity_class   = r.severity_class
JOIN distributor     d  ON d.distributor_id    = n.distributor_id
JOIN shop            s  ON s.shop_id           = n.shop_id
ORDER BY r.recall_code, n.notified_at;

\echo '--- The new rule refuses an unknown class (expected ERROR)'
SAVEPOINT bad_class;
UPDATE recall_action SET severity_class = 4 WHERE recall_code = 'RC-2026-002';
ROLLBACK TO SAVEPOINT bad_class;

ROLLBACK;

\echo '--- After ROLLBACK the database is unchanged (expect 0 rows)'
SELECT column_name FROM information_schema.columns
WHERE table_name = 'recall_action' AND column_name = 'severity_class';
