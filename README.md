# Recall in Four Hours

A relational database for a biscuit factory that has to answer one question under pressure: **a supplier has recalled an ingredient lot, so which products, made on which days, from which lots, are affected?** The target is to answer it in four hours instead of four days.

This repository holds the schema and queries for **Parts 1 to 5 of the six-part team project**: the supply side (suppliers, ingredients, lots, allergens), the recipes side (formulas with dated versions and their ingredient quantities), the production side (batches, the lots that went into them, and leftover dough reworked into a later batch), the finished-goods side (products, individually coded packs, pallets, and the two trace queries that join the whole chain) and the distribution side (shops, distributors, the shipments that carry the pallets, and the recall question turned round: which shop holds a pack from this lot). Part 6 is not written yet.

- Engine: PostgreSQL
- Schema: 19 tables, 3NF, every table in `sql/`
- Queries: 34 across the five parts (4 + 5 + 6 + 11 + 8), each one saved with its output in `outputs/`
- Verified: the five scripts run clean, in order, on a fresh PostgreSQL database, and the query output is saved in `outputs/`

## What the system models

The product story is flour, nuts and chocolate, so the data has to follow an allergen from the supplier's lot, through the ingredient, into a specific version of a recipe, and on into the batches that were made from it, including dough that came back from an earlier batch as rework.

Five layers exist today:

1. **Supply.** A `supplier` delivers an `ingredient_lot` of one `ingredient`, with the supplier's own lot code, received and expiry dates, quantity in kg and a status. An `ingredient` can carry several `allergen`s and an allergen applies to several ingredients, so that link is a real many-to-many (`ingredient_allergen`).
2. **Recipes.** A `recipe` is a product formula (Butter Biscuit, Chocolate Chip Cookie). It is never edited in place: each change becomes a new `recipe_version` with the dates it was in force, and `recipe_version_ingredient` lists what that version contains and how much.
3. **Production and rework.** A `production_batch` is one batch of dough made from exactly one `recipe_version`, with the code printed on the factory sheet, the date and the kg made. `batch_input` records the kg taken from each `ingredient_lot`, one row per lot per batch. `rework` records leftover dough that left one batch and went into a later one, so it carries two references to `production_batch`: the batch that gave the dough and the batch that received it.
4. **Finished goods and tracing.** A `product` is one pack size of one recipe (a SKU), a `pack` is one individual pack with its own printed code, filled from exactly one `production_batch`, and a `pallet` is a labelled load. `pallet_pack` places one pack on one pallet, so a pallet can mix batches and products while a pack stands on at most one pallet. That is the chain the recall walks: lot to batch, batch to pack, pack to pallet.
5. **Distribution.** A `shipment` is one load handed to one `distributor` on one date. `shipment_pallet` says which shipment carried a `pallet` and which `shop` that pallet was delivered to. A pallet is labelled for its shop before it leaves, so it is in at most one shipment and goes to exactly one shop; a shipment can carry pallets for several shops, and a shop can receive pallets from several shipments. That is the last hop of the recall: the answer to "which shops are affected" is a walk from the lot to the shop.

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
| `product` | `product_id` | `recipe_id` | One pack size of one recipe (a SKU), with net weight and shelf life |
| `pallet` | `pallet_id` | - | One physical pallet, identified by the code on its label |
| `pack` | `pack_id` | `batch_id`, `product_id` | One individually coded consumer pack, with its packed and printed best-before date |
| `pallet_pack` | `pallet_pack_id` | `pallet_id`, `pack_id` | Which packs stand on which pallet, one row per pack |
| `shop` | `shop_id` | - | One outlet at one address; the name is unique per location, not on its own |
| `distributor` | `distributor_id` | - | Who a shipment is handed to, name unique |
| `shipment` | `shipment_id` | `distributor_id` | One load handed to one distributor on one date |
| `shipment_pallet` | `pallet_id` | `pallet_id`, `shipment_id`, `shop_id` | Which shipment carried a pallet and which shop it went to; keyed by the pallet, so a pallet ships once, and a trigger refuses moving it once its load has left |

Sample data shipped with the scripts: 6 suppliers, 12 ingredients, 5 allergens, 7 ingredient-allergen links, 19 lots, 4 recipes, 8 recipe versions, 50 version-ingredient rows, 6 production batches, 42 batch inputs, 4 rework rows, 6 products, 32 packs, 15 pallets, 31 pallet-pack links, 4 shops, 4 distributors, 5 shipments and 13 shipment-pallet rows. Of the 15 pallets, 13 are shipped: pallet 12 holds two packs and never left the factory, and pallet 14 is empty.

## Diagrams

Conceptual model (entities and relationships, Part 1 in dark blue, Part 2 in green, Part 3 in orange, Part 4 in purple, Part 5 in bright blue):

![Conceptual E-R diagram for Parts 1 to 5](diagrams/ER_conceptual_parts1-5.png)

Logical model (relational, 3NF, with primary and foreign keys):

![Logical model for Parts 1 to 5](diagrams/ER_logical_parts1-5.png)

The editable sources for both diagrams are in the same folder: `diagrams/ER_conceptual_parts1-5.drawio` and `diagrams/ER_logical_parts1-5.drawio`. They carry the same entities, columns, keys and relationships as the two images above, and open for editing in [diagrams.net](https://app.diagrams.net) or the draw.io desktop app.

A crow's foot marks the many end of a relationship and the two bars mark the one end. `pack` and `pallet_pack` are joined by a zero-or-one symbol instead of a crow's foot, because `UNIQUE (pack_id)` on `pallet_pack` allows a pack to stand on at most one pallet. The same applies to `pallet` and `shipment_pallet`: `pallet_id` is the primary key there, so a pallet is in zero or one shipment. `pallet` and `shop` are joined through that table as well: a pallet is delivered to exactly one shop, so the shop end of the relationship carries the mandatory-one symbol.

## How to run it

Requires PostgreSQL with the `btree_gist` extension (it ships with the standard PostgreSQL packages; Part 2 creates it).

```bash
createdb recall
psql -d recall -v ON_ERROR_STOP=1 -f sql/part1_supply_postgres_v2.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part2_recipes_postgres.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part3_production_postgres.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part4_packs_postgres.sql
psql -d recall -v ON_ERROR_STOP=1 -f sql/part5_shipment_postgres.sql
psql -d recall                      -f sql/part3_tests.sql   # optional, errors are expected
psql -d recall                      -f sql/part4_tests.sql   # optional, errors are expected
psql -d recall                      -f sql/part5_tests.sql   # optional, errors are expected
```

Order matters: Part 2 references `ingredient`, `allergen` and `ingredient_allergen` from Part 1, Part 3 references `ingredient_lot` from Part 1 and `recipe_version` from Part 2, Part 4 references `recipe` from Part 2 and `production_batch` from Part 3, and Part 5 references `pallet` from Part 4. Parts 1 and 2 start with `DROP TABLE IF EXISTS ... CASCADE` for their own tables, so they can be re-run on the same database while the team is working on it. Parts 3, 4 and 5 have no `DROP` on purpose: `DROP TABLE production_batch CASCADE` would silently delete any foreign key that a later part points at it. To start a part over, run its reset script and then its main script again: `sql/part5_reset.sql` then `sql/part5_shipment_postgres.sql`, `sql/part4_reset.sql` then `sql/part4_packs_postgres.sql`, `sql/part3_reset.sql` then `sql/part3_production_postgres.sql`. The reset scripts use a plain `DROP` and no `CASCADE`, so they stop with an error instead of touching a later part's tables, which also means they have to run in reverse order: 5, then 4, then 3. Each reset drops its tables in a single statement, so a refused reset leaves the part's tables as they were. Re-running part 1 or 2 removes the foreign keys that point at their tables, so run those two steps afterwards.

The captured output of exactly these commands on a fresh database is in `outputs/output_part1.txt`, `outputs/output_part2.txt`, `outputs/output_part3.txt`, `outputs/output_part4.txt` and `outputs/output_part5.txt`, and the runs of the tests are in `outputs/output_part3_tests.txt`, `outputs/output_part4_tests.txt` and `outputs/output_part5_tests.txt`.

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

Part 4, `sql/part4_packs_postgres.sql`:

| Query | Question | Rows returned |
| --- | --- | --- |
| Q1 | Forward trace: which pallets hold a pack from a batch that used lot 2, and how many of each pallet's packs are affected | 9 |
| Q2 | Forward trace of a lot that was never used (lot 1), which must come back empty | 0 |
| Q3 | Forward trace: which affected packs of lot 2 stand on no pallet yet | 1 |
| Q4 | Recall size per product for lot 7: affected packs, and how many of them are on a pallet | 4 |
| Q5 | Backward trace: which lots went into pack `PK-000023`, with the fewest rework steps for each | 14 |
| Q6 | Backward trace of a pack whose batch received no rework (`PK-000011`) | 4 |
| Q7 | Complaint lookup: pack code to product, batch, packed and best-before dates, and pallet | 2 |
| Q8 | Pallets that mix batches or mix SKUs | 3 |
| Q9 | Packs per batch and SKU, including a batch with no packs | 9 |
| Q10 | Empty pallets and SKUs that were never packed | 3 |
| Q11 | The data checks across Parts 2 to 4, expected to be empty | 0 |

Q1 and Q5 are the two queries the project asks for, and they are the reason Part 4 exists. Q1 on lot 2 returns nine pallets, but only pallets 1 to 3 are reachable without following rework: `PB-005` and `PB-006` never received lot 2 directly, they received dough from `PB-001`. Q3 is the other half of a recall report: pack `PK-000020` is affected and stands on no pallet, so a pallet list alone would leave it in the factory. Q5 answers the complaint direction, and its `rework_steps` column separates the lots that went into the pack's own batch (0 steps) from the ones that arrived through reworked dough. Q11 returns the rows a `CHECK` cannot see, because they compare columns of different tables: a pack whose product is made from another recipe than its batch, a pack packed before its batch was produced, and a pallet built before one of its packs was packed. The constraint tests are in `sql/part4_tests.sql`: nine statements that must be refused, the rest of the keys, the two traces, and the reset refusing to run while a later part still points at `pallet`.

Part 5, `sql/part5_shipment_postgres.sql`:

| Query | Question | Rows returned |
| --- | --- | --- |
| Q1 | Recall: which shops hold packs made from lot 2, and how many packs each | 4 |
| Q2 | Recall refinement: which pallets hold packs from lot 7 but are not wholly affected, so the clean packs can be saved | 1 |
| Q3 | Recall: which shipments and distributors carried lot 2, and how many pallets each | 4 |
| Q4 | Recall: which pallets hold packs from lot 2 and never left the factory | 1 |
| Q5 | Every pallet that was never shipped, empty ones included | 2 |
| Q6 | Shipments per distributor, including the one with none | 4 |
| Q7 | Which shops lot 3 reached (the function on its own) | 4 |
| Q8 | A lot that reached no shop (lot 18 went into a batch that was never packed) | 0 |

Q1 is the end of the chain the whole database exists for: lot to batch, batch to pack, pack to pallet, pallet to shop, and it returns the four shops that hold the 17 affected packs which are on shipped pallets. Q2 is the question that follows the first answer at the shop door: a pallet that mixes batches can be only partly affected, so the shop can keep the packs that are clean instead of scrapping the load. Q3 and Q4 answer the other half of a recall report, where the packs are right now: with a distributor, or still in the factory. Q5 is why pallet 12 exists in the sample data: two affected packs that no shipment ever picked up. The soft rules a `CHECK` cannot see, the ones Parts 3 and 4 keep in `v_part3_data_checks` and `v_part4_data_checks`, are in `v_part5_data_checks` here, and the constraint tests are in `sql/part5_tests.sql`.

## Team split

| Part | Scope | Owner | Status |
| --- | --- | --- | --- |
| 1 | Supply: suppliers, ingredients, lots, allergens | Member 1 | Done, in `sql/part1_supply_postgres_v2.sql` |
| 2 | Recipes: recipes, versions, version ingredients | Member 2 (Karim) | Done, in `sql/part2_recipes_postgres.sql` |
| 3 | Production: batches, the lots in each batch, and rework | Member 3 | Done, in `sql/part3_production_postgres.sql` |
| 4 | Finished goods and tracing: products, packs, pallets, and the forward and backward traces | Member 4 | Done, in `sql/part4_packs_postgres.sql` |
| 5 | Distribution: shops, distributors, shipments, and the pallets on them | Member 5 | Done, in `sql/part5_shipment_postgres.sql` |
| 6 | Quarantine and recall actions (`QuarantineAction`) | Member 6 | Pending |

Part 6 is not in this repository. Anything it needs from Parts 1 to 5 is in the integration keys below. Part 5's `shipment_pallet` takes `pallet_id` from `pallet`, so `part4_reset.sql` refuses to run while that foreign key exists: reset Part 5 first, then Part 4.

## Conventions

- A primary key is named `<table>_id`. The team agreement documents two exceptions, both because the factory already has a name for the thing: `ingredient_lot` uses `lot_id`, because "lot" is what the intake sheet and the recall procedure call it, and `production_batch` uses `batch_id`, because the production sheet calls it a batch code.
- A foreign key column carries the name of the primary key it points at, so joins are always `a.ingredient_id = b.ingredient_id`. No table invents its own column name for someone else's key.
- Integration keys between parts:
  - Part 2 joins Part 1 on `ingredient_id`.
  - Part 3 joins Part 2 on `recipe_version_id`, not on `recipe_id`.
  - Part 3 joins Part 1 on `batch_input.lot_id`.
  - Part 4 joins Part 2 on `product.recipe_id`, and Part 3 on `pack.batch_id`.
  - Part 5 joins Part 4 on `shipment_pallet.pallet_id`, and reaches Part 1 the way Part 4 does: `pack.batch_id` -> `batch_input.lot_id`.
  - Lot-level traceability in Part 6 runs through `lot_id`.
- One table has a surrogate key where the team agreement first wrote a pair of foreign keys: `pallet_pack` has `pallet_pack_id` as its key, plus `UNIQUE (pack_id)`, because a pack may stand on at most one pallet and the naming rule asks for a `<table>_id` key. `shipment_pallet` makes the opposite call, and it is the third documented exception to the naming rule: its primary key is `pallet_id`, with no `shipment_pallet_id` at all. The reason is that the pallet is the identity of the row: a pallet is delivered at most once, so `(pallet_id)` and `(pallet_id, shipment_id)` would allow exactly the same rows, and a surrogate key would add a number that means nothing. The same natural-key argument would have worked for `pallet_pack`, which is why the two tables look inconsistent at first glance: `pallet_pack` keeps a surrogate key because the team agreement asked for one there, and `shipment_pallet` is keyed by the pallet because that key is also the rule "one pallet, one shipment".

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
10. **A pack pins the batch and the product, not the other way round.** `pack` carries both `batch_id` and `product_id`. The alternative, a product on the batch, would forbid packing one batch into two sizes, and `PB-001` is packed as a 200 g and a 400 g product on purpose. The price is that a pack's product and its batch's recipe version can disagree, so that pair is reported by `v_part4_data_checks` rather than refused by a `CHECK`, which cannot read another table.
11. **One row per individual pack.** A packing run with a quantity would be smaller, but a customer complaint quotes the code printed on one pack, so the pack has to be a row with its own key before a trace can start from it.
12. **`best_before_date` is stored on the pack, not computed from the product.** Shelf life is a product fact and it can change; the date printed on a pack must not change when it does. Storing the printed date keeps a pack in a shop saying what it said on the day it was packed.
13. **A pack stands on at most one pallet, enforced by `UNIQUE (pack_id)`.** `pallet_pack` is the team agreement's association table, and the unique constraint is what turns an unrestricted many-to-many into the real rule. A pallet with no rows is an empty pallet, which is why pallet 14 exists in the sample data and Q10 can find it.
14. **Neither trace has a depth limit.** Q1 to Q4 walk downstream from a lot with `UNION` on the batch id, so a repeat ends the walk. Q5 walks upstream with a path array, as Part 3 Q3 does, so a rework loop in bad data cannot make it run forever and a chain of any length is followed to the end. A fixed depth limit was tried first and dropped: on a chain longer than the limit the backward trace returned no rows at all, which is the worst answer a recall can give.

15. **A pallet is assigned to one shop from the moment it moves, and a trigger enforces it.** `shipment_pallet` is keyed by `pallet_id`, so a pallet can appear in one row only: one shipment, one shop, no splitting. The factory labels the pallet for its shop before it leaves, and a pallet is one physical load that cannot be handed to two shops. The alternative, a shipment line carrying a quantity of packs, would allow a pallet to be split across two shipments or two shops, and the team agreement rules that out. A key alone would still allow an `UPDATE` to move the row, so `trg_shipment_pallet_validate` refuses, the way Part 3's triggers guard `rework`, any move to another shipment or shop and any delete once the shipment the pallet is on has reached its date. While that load is still dated in the future the pallet can be re-planned, which is what the factory does when a truck has not been loaded yet; T12 to T16 in `sql/part5_tests.sql` show both halves. What it does not cover: someone can still move a shipment's own `shipment_date` later and unlock the pallets on it, and the model cannot record a pallet that came back and went out again, which would need a return table of its own.

16. **"Partially shipped" is not a state this model can hold; "partially affected" is.** Once the pallet is the unit of shipping, a pallet is either shipped or it is not, so a query for "pallets only partially shipped" is either a contradiction or a different question wearing that name. Two questions it can be: pallets holding packs that are in no shipment, which is Q4 and Q5 and really means "not shipped at all", and pallets holding packs from an affected lot where only some of the packs are affected, which is Q2 and is real, because a pallet may mix batches (pallet 2 in the sample data holds packs from two batches). Q2 is the one worth having: it is what lets a shop keep the clean packs instead of scrapping the whole pallet.

17. **The shipment carries the distributor; the pallet carries the shop.** `shipment` holds `distributor_id` and no `shop_id`; `shipment_pallet` holds `shop_id`. A shipment is one load handed to one distributor, and the shops are already decided on the pallets inside it, so one shipment can deliver to several shops (shipment 1 in the sample data goes to three). Putting the shop on `shipment` would have forced one shipment per shop and lost the fact that one truck carried them all. What the model does not record yet is delivery: there is a dispatch date, no receipt date and no shipment status, so "when did the shop get it" is answered with the date the load left.
