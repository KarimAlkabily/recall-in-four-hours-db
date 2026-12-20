# Recall in Four Hours

A relational database for a biscuit factory that has to answer one question under pressure: **a supplier has recalled an ingredient lot, so which products, made on which days, from which lots, are affected?** The target is to answer it in four hours instead of four days.

This repository holds the schema and queries for **Parts 1 to 3 of the six-part team project**: the supply side (suppliers, ingredients, lots, allergens), the recipes side (formulas with dated versions and their ingredient quantities) and the production side (batches, the lots that went into them, and leftover dough reworked into a later batch). Parts 4 to 6 are not written yet.

- Engine: PostgreSQL
- Schema: 11 tables, 3NF, every table in `sql/`
- Verified: the three scripts run clean, in order, on a fresh PostgreSQL 16 database, and the query output is saved in `outputs/`

## What the system models

The product story is flour, nuts and chocolate, so the data has to follow an allergen from the supplier's lot, through the ingredient, into a specific version of a recipe, and on into the batches that were made from it, including dough that came back from an earlier batch as rework.

Three layers exist today:

1. **Supply.** A `supplier` delivers an `ingredient_lot` of one `ingredient`, with the supplier's own lot code, received and expiry dates, quantity in kg and a status. An `ingredient` can carry several `allergen`s and an allergen applies to several ingredients, so that link is a real many-to-many (`ingredient_allergen`).
2. **Recipes.** A `recipe` is a product formula (Butter Biscuit, Chocolate Chip Cookie). It is never edited in place: each change becomes a new `recipe_version` with the dates it was in force, and `recipe_version_ingredient` lists what that version contains and how much.
3. **Production and rework.** A `production_batch` is one batch of dough made from exactly one `recipe_version`, with the code printed on the factory sheet, the date and the kg made. `batch_input` records the kg taken from each `ingredient_lot`, one row per lot per batch. `rework` records leftover dough that left one batch and went into a later one, so it carries two references to `production_batch`: the batch that gave the dough and the batch that received it.

## Schema at a glance

| Table | Primary key | Foreign keys | Purpose |
| --- | --- | --- | --- |
| `supplier` | `supplier_id` | - | Who delivered the ingredient |
| `ingredient` | `ingredient_id` | - | Ingredient master list, name is unique |
| `allergen` | `allergen_id` | - | Allergen master list, name is unique |
| `ingredient_allergen` | `(ingredient_id, allergen_id)` composite | `ingredient_id`, `allergen_id` | Which allergens an ingredient carries (M:N) |
| `ingredient_lot` | `lot_id` | `ingredient_id`, `supplier_id` | One delivery of one ingredient, with dates, kg and status |
| `recipe` | `recipe_id` | - | The product formula, name is unique |
| `recipe_version` | `recipe_version_id` | `recipe_id` | One dated, immutable version of a formula |
| `recipe_version_ingredient` | `recipe_version_ingredient_id` | `recipe_version_id`, `ingredient_id` | Ingredient and kg per 100 kg of dough inside one version |
| `production_batch` | `batch_id` | `recipe_version_id` | One batch of dough: code, production date, kg made |
| `batch_input` | `batch_input_id` | `batch_id`, `lot_id` | kg of one lot used in one batch, unique per batch and lot |
| `rework` | `rework_id` | `source_batch_id`, `target_batch_id`, both to `production_batch` | Leftover dough from one batch added to a later batch |

Sample data shipped with the scripts: 6 suppliers, 12 ingredients, 5 allergens, 7 ingredient-allergen links, 19 lots, 4 recipes, 8 recipe versions, 50 version-ingredient rows, 6 production batches, 42 batch inputs and 4 rework rows.

## Diagrams

Conceptual model (entities and relationships, Part 1 in blue, Part 2 in green, Part 3 in orange):

![Conceptual E-R diagram for Parts 1 to 3](diagrams/ER_conceptual_parts1-3.png)

Logical model (relational, 3NF, with primary and foreign keys):

![Logical model for Parts 1 to 3](diagrams/ER_logical_parts1-3.png)

The editable sources for both diagrams are in the same folder: `diagrams/ER_conceptual_parts1-3.drawio` and `diagrams/ER_logical_parts1-3.drawio`. They carry the same entities, columns, keys and relationships as the two images above, and open for editing in [diagrams.net](https://app.diagrams.net) or the draw.io desktop app.

## How to run it

Requires PostgreSQL with the `btree_gist` extension (it ships with the standard PostgreSQL packages; Part 2 creates it).

```bash
createdb recall
psql -d recall -v ON_ERROR_STOP=1 -f sql/part1_supply_postgres_v2.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part2_recipes_postgres.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part3_production_postgres.sql
psql -d recall                      -f sql/part3_tests.sql   # optional, errors are expected
```

Order matters: Part 2 references `ingredient`, `allergen` and `ingredient_allergen` from Part 1, and Part 3 references `ingredient_lot` from Part 1 and `recipe_version` from Part 2. Parts 1 and 2 start with `DROP TABLE IF EXISTS ... CASCADE` for their own tables, so they can be re-run on the same database while the team is working on it. Part 3 has no `DROP` on purpose: `DROP TABLE production_batch CASCADE` would silently delete any foreign key that a later part points at it. To start Part 3 over, run `sql/part3_reset.sql` and then `sql/part3_production_postgres.sql` again. The reset script uses a plain `DROP`, so it stops with an error instead of touching a later part's tables. Re-running part 1 or 2 removes the foreign keys that point at their tables, so run those two steps afterwards.

The captured output of exactly these commands on a fresh database is in `outputs/output_part1.txt`, `outputs/output_part2.txt` and `outputs/output_part3.txt`, and the run of the tests is in `outputs/output_part3_tests.txt`.

## What the queries answer

Part 1, `sql/part1_supply_postgres_v2.sql`:

| Query | Question | Rows returned |
| --- | --- | --- |
| Q1 | Which lots are under quarantine? | 3 |
| Q2 | How many lots has each supplier delivered (including suppliers with none)? | 6 |
| Q3 | Which lots carry an allergen, and which allergens? | 13 |
| Q4 | Which available lots expire within 30 days of a given date? | 1 |

Q2 uses a `LEFT JOIN` so a supplier with no lots shows `0` instead of disappearing, which matters the first time a new supplier is added.

Part 2, `sql/part2_recipes_postgres.sql`:

| Query | Question | Rows returned |
| --- | --- | --- |
| Q1 | Which recipe versions use a given allergen, and through which ingredients? | 6 for `Milk` |
| Q2 | What changed between consecutive versions of each recipe (added, removed, quantity changed)? | 10 |
| Q3 | Which version of each recipe was in force on a given date? | 4 |
| Q4 | What is the full allergen declaration of every recipe version? | 8 |
| Q5 | Which ingredients are used by a recipe version but were never received as a lot? | 1 |

Q2 and Q5 are the ones worth reading: Q2 diffs versions row by row with a `FULL OUTER JOIN`, so an ingredient that was swapped out (margarine to butter) is visible as one `REMOVED` and one `ADDED` line rather than being silently lost. Q5 crosses Part 2 back into Part 1 and finds the ingredient the sample data deliberately never delivered (`Vanilla extract`).

Part 3, `sql/part3_production_postgres.sql`:

| Query | Question | Rows returned |
| --- | --- | --- |
| Q1 | What is the total rework quantity per batch, kg received and kg given? | 6 |
| Q2 | Which batches received rework from a given batch (`PB-001`)? | 2 |
| Q3 | Which lots are behind a batch, directly or through rework (`PB-006`)? | 14 |
| Q4 | Which batches did a lot reach, directly or through rework (lot 2)? | 3 |
| Q5 | The data checks across Parts 1 to 3, expected to be empty | 0 |
| Q6 | Which recipe ingredients have no lot recorded for their batch? | 1 |

Q1 and Q2 are the two queries the team split asks for. Q3 and Q4 are the ones worth reading: both are recursive CTEs that keep the path they walked as a cycle guard, so a loop in the rework data cannot make them run forever. Q4 on lot 2 is why rework matters: `PB-005` never used lot 2, but it received dough from `PB-001`, so it is affected too. Q5 runs the checks that cannot be enforced row by row at insert time, such as a batch's quantity not matching its inputs plus the rework it received.

## Team split

| Part | Scope | Owner | Status |
| --- | --- | --- | --- |
| 1 | Supply: suppliers, ingredients, lots, allergens | Member 1 | Done, in `sql/part1_supply_postgres_v2.sql` |
| 2 | Recipes: recipes, versions, version ingredients | Member 2 (Karim) | Done, in `sql/part2_recipes_postgres.sql` |
| 3 | Production: batches, the lots in each batch, and rework | Member 3 | Done, in `sql/part3_production_postgres.sql` |
| 4 | Not started | - | Pending |
| 5 | Not started | - | Pending |
| 6 | Quarantine and recall actions (`QuarantineAction`) | Member 6 | Pending |

Parts 4 to 6 are not in this repository. Anything they need from Parts 1 to 3 is in the integration keys below.

## Conventions

- A primary key is named `<table>_id`. The team agreement documents one exception: `ingredient_lot` uses `lot_id`, because "lot" is what the factory calls it on the intake sheet and in the recall procedure.
- A foreign key column carries the name of the primary key it points at, so joins are always `a.ingredient_id = b.ingredient_id`. No table invents its own column name for someone else's key.
- Integration keys between parts:
  - Part 2 joins Part 1 on `ingredient_id`.
  - Part 3 joins Part 2 on `recipe_version_id`, not on `recipe_id`.
  - Part 3 joins Part 1 on `batch_input.lot_id`.
  - Lot-level traceability in Parts 4 to 6 runs through `lot_id`.

## Design decisions worth defending

1. **A version is a row, never an edit.** `recipe_version` is append-only: a formula change creates a new row with its own `effective_from`, and the old row keeps the dates it was used. Overwriting a recipe would destroy the only record of what was in the product when a batch was made, which is exactly the record a recall needs.
2. **Two versions of one recipe cannot be effective on the same day.** Enforced by an exclusion constraint on `recipe_version`, `EXCLUDE USING gist (recipe_id WITH =, daterange(effective_from, effective_to, '[]') WITH &&)`, which needs `btree_gist`. This is a constraint, not a convention: inserting an overlapping version is rejected by the database (checked, the insert fails). Without it, "which version was in force on this date" could return two answers.
3. **`effective_to IS NULL` means still in force.** An open-ended version needs no end date guess, a `CHECK` keeps `effective_to >= effective_from`, and `UNIQUE (recipe_id, version_no)` keeps version numbering unambiguous.
4. **An ingredient appears at most once per version.** `UNIQUE (recipe_version_id, ingredient_id)` plus `CHECK (quantity > 0)`. Quantity is kg per 100 kg of dough, so a formula scales to any batch size without recomputing stored numbers.
5. **Allergens are never copied onto a recipe.** A version's allergen declaration is derived by joining `recipe_version_ingredient` to `ingredient_allergen`. Correct an allergen on an ingredient once and every recipe that uses it is corrected, which is the behaviour a recall needs and the reason `ingredient_allergen` is a table rather than a text column.
6. **A lot is unique per supplier, not globally.** `UNIQUE (supplier_id, ingredient_id, supplier_lot_code)` allows two suppliers to use the same code. The sample data has `L-100` from two different suppliers on purpose, because that is what real intake sheets look like, and a global unique code would have rejected the second delivery.
7. **Lot status is a closed vocabulary.** `CHECK (status IN ('available', 'quarantined', 'rejected', 'consumed'))`. This is the lot's current condition only; the history of who quarantined what, when and why belongs to Part 6, so the two parts do not compete for the same fact.
8. **A production batch pins `recipe_version_id`, not `recipe_id`.** A batch has to resolve to the exact formula that was in force on the day it was made. Storing the recipe and looking the version up by date later would give a different answer as soon as anyone backdates a version, so the version id is stored. Part 2 Q3 resolves that version at the moment the batch is recorded.
9. **Rework is one table with two references to the batch, not two tables.** `rework` names the batch the dough came from and the batch it went into, so a chain of rework is a chain of rows instead of a second structure to keep in step. The database refuses a batch reworked into itself, a target batch earlier than its source, a rework date outside the two batch days, more dough reworked out than the batch made, and a rework chain that closes a circle. Tracing in either direction is then one recursive query (Part 3 Q3 and Q4).
