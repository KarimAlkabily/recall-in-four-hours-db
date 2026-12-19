# Part 3: Production & Rework

Production batches, the ingredient lots that went into each batch, and leftover dough that was reworked into a later batch. This is the link between Part 1 (lots) and Part 4 (packs): once a lot is known, this part says which batches it reached, directly or through rework dough.

- Engine: PostgreSQL (verified on 16.x, fresh database, parts 1, 2 and 3 in order)
- Tables: 3 (`production_batch`, `batch_input`, `rework`), plus 2 validation triggers and 1 data-check view
- Owner: Member 3

## Files

| File | What it is |
| --- | --- |
| `sql/part3_production_postgres.sql` | Tables, triggers, sample data, data-check view, queries Q1 to Q6. No DROP statements. |
| `sql/part3_reset.sql` | Drops only Part 3 objects. No `CASCADE`, so it refuses to run while Part 4 or later depends on these tables. |
| `sql/part3_tests.sql` | 16 constraint and trigger tests. Run without `ON_ERROR_STOP`. |
| `outputs/output_part3.txt` | Captured output of the main script on a fresh database. |
| `outputs/output_part3_tests.txt` | Captured output of the tests. |

## Run order

```bash
createdb recall
psql -d recall -v ON_ERROR_STOP=1 -f sql/part1_supply_postgres_v2.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part2_recipes_postgres.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part3_production_postgres.sql
psql -d recall                      -f sql/part3_tests.sql      # optional, errors are expected
```

Part 3 needs `ingredient_lot` (Part 1) and `recipe_version` (Part 2) to exist. Part 4 and later run after it.

### Starting Part 3 over

```bash
psql -d recall -v ON_ERROR_STOP=1 -f sql/part3_reset.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part3_production_postgres.sql
```

The main script has no `DROP ... CASCADE` on purpose. `DROP TABLE production_batch CASCADE` would silently delete the foreign key `pack.batch_id` of Part 4. The reset script uses a plain `DROP`, so if Part 4 is loaded it stops with an error and changes nothing of theirs. To reset everything, drop the later parts first (6, 5, 4), then run `part3_reset.sql`.

Parts 1 and 2 still start with `DROP ... CASCADE`. Re-running them removes the foreign keys that point at their tables, including `production_batch.recipe_version_id`. After re-running part 1 or 2, always run `part3_reset.sql` and then `part3_production_postgres.sql` again.

## Integration keys

| Direction | Key | Meaning |
| --- | --- | --- |
| Part 1 to Part 3 | `batch_input.lot_id` references `ingredient_lot(lot_id)` | Which lot went into which batch |
| Part 2 to Part 3 | `production_batch.recipe_version_id` references `recipe_version(recipe_version_id)` | The exact formula used, not `recipe_id` |
| Part 3 to Part 4 | `production_batch(batch_id)` | Main table of this part. `pack.batch_id` must reference it. |
| Part 3 to Part 6 | `rework(source_batch_id, target_batch_id)` | A recall must follow rework dough, see Q4 |

## Schema

| Table | Primary key | Foreign keys | Purpose |
| --- | --- | --- | --- |
| `production_batch` | `batch_id` | `recipe_version_id` | One batch of dough: code, date, kg made |
| `batch_input` | `batch_input_id` | `batch_id`, `lot_id` | kg of one lot used in one batch, unique per (batch, lot) |
| `rework` | `rework_id` | `source_batch_id`, `target_batch_id` | Leftover dough from a batch added to a later batch, as in the team agreement |

`quantity` is `DECIMAL(10,2)` in kg everywhere.

## Rules the database enforces

Table constraints: quantities are positive, a batch cannot be reworked into itself, a lot appears once per batch, every foreign key exists.

Trigger `rework_validate` (on insert and update of `rework`):

- the target batch is not earlier than the source batch;
- `rework_date` lies between the source batch day and the target batch day;
- the new row does not close a circular chain (A to B to C to A is rejected);
- the total reworked out of a batch does not exceed the kg that batch made.

Trigger `batch_input_validate` (on insert and update of `batch_input`):

- the batch day is inside the lot's received and expiry dates;
- the total used from a lot does not exceed the kg received.

## Rules the data-check view reports

Some rules cannot be checked row by row at insert time, because the rows arrive one at a time. `v_part3_data_checks` lists every violation, and returns 0 rows on the sample data:

- batch date outside the recipe version's effective dates;
- lot used outside its received and expiry dates, or beyond the kg received;
- input ingredient that is not in the batch's recipe version;
- rework dates out of order, or more rework given than the batch made;
- **batch quantity must equal the kg of inputs plus the kg of rework received.**

The last rule is why PB-005 is 112.50 kg (100 kg of inputs plus 12.50 kg from PB-001), PB-006 is 116.00 kg (100 kg plus 8.00, 5.00 and 3.00), and PB-003 is 90.00 kg (its inputs add up to 90). Run `SELECT * FROM v_part3_data_checks;` after loading any new batch.

## Queries

| Query | Question | Rows on sample data |
| --- | --- | --- |
| Q1 | Total rework quantity per batch (received and given) | 6 |
| Q2 | Which batches received rework from a given batch (`PB-001`) | 2 |
| Q3 | Every lot behind a batch, directly or through rework (`PB-006`) | 14 |
| Q4 | Every batch a lot reached, directly or through rework (lot 2) | 3 |
| Q5 | Data checks across Parts 1 to 3, expected empty | 0 |
| Q6 | Recipe ingredients with no lot recorded for a batch, information only | 1 |

Q1 and Q2 are the two queries in the team split. Q3 and Q4 are for tracing: they use a recursive CTE with a path array as a cycle guard, so a loop in the rework data can never make them run forever.

Q4 on lot 2 (quarantined flour) shows why rework matters: PB-005 never used lot 2, but it received dough from PB-001, so it is affected.

Q6 returns `Skimmed milk powder` for PB-003. That wafer batch was made without it, because the only lot of it (lot 17) was rejected at intake. It is information, not an error.

## Tests

`sql/part3_tests.sql` has 16 tests, all captured in `outputs/output_part3_tests.txt`:

| Tests | What they show |
| --- | --- |
| T1 to T6 | Table constraints reject bad rows: self rework, negative quantity, duplicate lot, missing lot, missing recipe version, zero batch quantity |
| T7 to T11 | Triggers reject rework into an earlier batch, rework dates out of range, too much rework, lot over-use |
| T12, T13 | A three-batch circular rework and a lot used before it was received are rejected (inside a rolled-back transaction) |
| T14 | A valid rework is accepted, and the data check then reports the quantity imbalance it causes |
| T15 | The recursive queries stop on a forced loop X1, X2, X3, X1 |
| T16 | `part3_reset.sql` refuses to drop `production_batch` while another table depends on it |

Nothing in the tests changes the sample data. Failed inserts use up identity values, so a new row after the tests may get a higher id than expected, which is normal.

## Known limits

- Changing `production_date` or `quantity` of an existing batch is not re-validated by a trigger. The data-check view catches the result.
- The quantity balance (inputs plus rework received) is reported, not blocked, so the three parts of a batch can be loaded in any order.
