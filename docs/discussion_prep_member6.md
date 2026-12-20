# Discussion Preparation: Member 6

Five of the 15 marks are individual: "Each member answers questions alone and explains their own part." The brief also says **every member must be able to explain the whole model**, and the instructor will add **one surprise business rule** that the team must analyse before touching the database.

This guide has four parts: run the project on your own machine, know Part 6 cold, know the whole model, and rehearse the change request.

---

## 1. Run the whole project on your own machine

Do this once before the discussion, so you have seen every output yourself.

PostgreSQL 16 is installed, but its tools are not on `PATH`, and the `postgres` password of the installed service was set by the silent installer. The route that needs neither is a private database server in a folder of your own, with no password, on port 5499. On Member 6's computer it already exists, in the folder `$HOME\pgtest`, with a `recall` database in it. Run these from PowerShell **in the repository root** (`recall-in-four-hours-db`, not `sql`).

Add the tools to `PATH` for this window:

```powershell
$env:Path = "C:\Program Files\PostgreSQL\16\bin;$env:Path"
```

Start the server if it is not running (after a restart of the PC). It says "another server might be running" if it already is, which is fine:

```powershell
pg_ctl -D "$HOME\pgtest" -o "-p 5499" -l "$HOME\pgtest.log" start
```

Rebuild the whole project from zero. The first command deletes the old `recall` database on this private server only:

```powershell
dropdb -p 5499 -U postgres --if-exists recall
```

```powershell
createdb -p 5499 -U postgres recall
```

```powershell
psql -p 5499 -U postgres -d recall -v ON_ERROR_STOP=1 -f sql/run_all.sql
```

(On another computer with no private server yet, create one first with `initdb -D "$HOME\pgtest" -U postgres -A trust -E UTF8`.)

Then try things by hand:

```powershell
psql -p 5499 -U postgres -d recall
```

Inside `psql`, useful commands are `\dt` (tables), `\d recall_action` (one table with its constraints and triggers), `SELECT * FROM recall_scope(2);`, and `\q` to quit. To stop the server: `pg_ctl -D "$HOME\pgtest" stop`.

Expected: `run_all.sql` ends with every part's data checks at 0 and the row count of all 22 tables (quarantine 7, recall 3, notices 9). The saved copy is `outputs/output_run_all.txt`. One row of Part 4 Q10 can print in a different position, because that query has no `ORDER BY` on that column; the rows themselves are the same.

---

## 2. Part 6: questions you should expect, with short answers

Read `sql/part6_recall_postgres.sql` alongside these. The answers are deliberately short, so you can say them in your own words.

**Tables**

1. *Why is quarantine a table and not a column on the lot?* A lot can be quarantined more than once (lot 2: November, then December). A column keeps only the last one; a table keeps the history.
2. *Then why does `ingredient_lot` still have a `status` column?* It is the lot's condition **now**, which Parts 1 and 3 read. The trigger `quarantine_action_sync` recomputes it from the history after every change, so the two cannot disagree.
3. *How do you stop two open quarantines on one lot?* A partial unique index: `UNIQUE (lot_id) WHERE released_on IS NULL`. Uniqueness applies only to open rows.
4. *What does `CHECK ((outcome = 'open') = (released_on IS NULL))` mean?* Both sides are true or false, and they must be equal: a quarantine is open exactly when it has no release date.
5. *Why `TIMESTAMP` for a recall and `DATE` for a quarantine?* The recall deadline is four hours, and a date cannot tell 10:00 from 14:05. A quarantine is decided per day.
6. *Why does a notice have both a distributor and a shop?* The distributor carries the packs back, so it is the one told, and one shop can be served by two distributors (Seoudi Zamalek: Nile Fresh and Delta Foods). The key `(recall, distributor, shop)` allows both.
7. *Why is the number of affected packs not stored on the notice?* It is calculated from the trace. A stored copy would go stale when a pallet record is corrected, and it would be a derived value, which 3NF avoids. Only what people report is stored: time, channel, confirmation, packs returned.
8. *Why can a recall have a `complaint_pack_id`?* When a customer complains, the recall starts from a pack. A `CHECK` makes it required for a complaint and forbidden otherwise.
9. *Why one lot per recall?* Each recall has its own four-hour clock, and "is this recall finished" then has one answer.

**Function and triggers**

10. *What does `recall_scope(lot)` return?* One row per affected pack: batch, pallet, shipment, distributor, shop, and where it is now ("at shop", "pallet in factory", "not on a pallet").
11. *Why `LEFT JOIN` in it?* A plain `JOIN` drops packs that are on no pallet or never shipped, which are exactly the 3 packs still in the factory that must be held back.
12. *How does it handle rework?* It calls Part 5's `batches_from_lot`, a recursive query that follows rework. That is why lot 2 reaches `PB-005` and `PB-006`.
13. *Name the five triggers.* Status sync (3a); history cannot be deleted or rewritten, for quarantine (3b) and recall (3c); a quarantined or rejected lot cannot go into a batch (3d); a pallet under an open recall cannot ship (3e).
14. *Why can't a recall be closed early?* Trigger 3c lists every distributor/shop pair that received affected packs and has no notice, and refuses to close while the list is not empty, naming the missing pairs.
15. *Why are the guards called `..._validate_quarantine` and `..._validate_recall`?* PostgreSQL runs a table's `BEFORE` triggers alphabetically. These names sort after each part's own `..._validate` trigger, so Parts 3 and 5 still report their own errors first (problems log 7).
16. *`AFTER` or `BEFORE`?* The sync is `AFTER`: it reacts to a row that has been saved. The guards are `BEFORE`: they must stop the row before it is saved.
17. *What is `v_part6_data_checks` for?* Rules a person may legitimately break, such as a precautionary notice to a shop that was not affected. They are reported (0 rows on clean data), not refused.

**Queries**

18. *Which is the most important query?* Q1, the four-hour report: from lot 2 to every distributor, shop and number of packs, plus the 3 packs still in the factory.
19. *What story does the sample data tell?* Recall `RC-2026-002` on lot 2: Canal Trading was told about Abou Ahmed at 14:05, after the 13:00 deadline (Q5). Delta Foods was never told about Seoudi Zamalek (Q4), because pallet 13 left after the recall opened (Q9). Hazelnut lot 4 was used while quarantined and reached 4 shops with no recall (Q6, Q8).
20. *How do you go from a complaint back to the lot?* Q10: a recursive query from the pack's batch, back through rework, to the lots, keeping a path array so a loop cannot run forever.

---

## 3. The whole model: one minute per part

You can be asked about any part. For each one, know what it stores, one key decision, and one query.

| Part | What it stores | Key decision to defend | Query to know |
| --- | --- | --- | --- |
| 1 Supply | suppliers, ingredients, allergens (M:N), lots | lot code unique per supplier, not globally (`L-100` twice) | Q3: lots carrying an allergen |
| 2 Recipes | recipes and dated, unchangeable versions | an exclusion constraint stops two versions overlapping in time | Q1: versions using an allergen (a required query) |
| 3 Production | batches, lots used, rework | rework is one table with two links to batch, and loops are refused | Q1: rework per batch (a required query) |
| 4 Packs | products, packs, pallets | one row per pack, because a complaint quotes one pack's code | Q1 forward trace, Q5 backward trace (both required) |
| 5 Distribution | shops, distributors, shipments | the shipment carries the distributor, the pallet carries the shop | Q1: shops holding lot 2 |
| 6 Recall | quarantine and recall history, notices | history tables; the pack count is derived, not stored | Q1: the four-hour report |

The chain, in one breath: **lot → batch (batch_input, plus rework, recursively) → pack → pallet (pallet_pack) → shipment and shop (shipment_pallet) → distributor.**

---

## 4. Rehearsing the surprise change request

The rule of the discussion: say which **entity classes, relationships and tables** change **before** touching the database. Practise the method on these likely requests. For each: new or changed entities, relationships, tables and keys, and which queries or triggers are affected.

**A. "Recalls have severity classes with different deadlines: 4, 24 and 72 hours."** (Rehearsed for real in `docs/change_request_practice.sql`: it runs, then rolls back.)
- New entity `recall_severity` (class, description, deadline hours). The deadline belongs to the class, not to the recall, so putting the hours on `recall_action` would break 3NF.
- New relationship: each recall must have exactly one class; each class may be given to many recalls. `recall_action` gets an FK `severity_class`, with default 1 so old recalls keep the four-hour rule.
- Q3, Q4 and Q5 use the class's hours instead of `INTERVAL '4 hours'`. Nothing else changes.

**B. "One recall can cover several lots."**
- New associative entity `recall_lot (recall_action_id, lot_id)`. `recall_action.lot_id` is removed, so the relationship between recall and lot becomes many-to-many.
- `recall_scope` is called once per lot and the results are combined. Trigger 3c checks the combined scope. The data checks "recall before lot was received" and "no quarantine before the recall" loop over the lots. Notices do not change: they are still per distributor and shop.
- Decision 20 has to be rewritten, and that is a fair trade-off to discuss: one clock per recall, but several lots behind it.

**C. "Record which individual packs came back, not just how many."**
- New entity `recall_return (recall_notice_id, pack_id, returned_at)`, with `UNIQUE (pack_id)` per recall.
- `recall_notice.packs_returned` becomes derived (a count of returns), so it should be **removed** to stay in 3NF.
- New data check: a returned pack must be in the recall's scope and delivered to that notice's shop.

**D. "Record the time a shipment leaves, not just the date."**
- No new entity. `shipment.shipment_date DATE` becomes `departed_at TIMESTAMP` in Part 5.
- That fixes problems log 10: Q9 can now judge a same-day shipment. Part 5's departure trigger and every query that uses `shipment_date` must change, and the saved outputs must be regenerated.

**E. "Lots are split: a 1,000 kg flour lot is divided into two silos with separate codes."** (The brief's story says "lots are merged and split".)
- New relationship lot → lot: `lot_split (parent_lot_id, child_lot_id, quantity)`, or a nullable `parent_lot_id` on `ingredient_lot` if a child has only one parent.
- Every forward trace must first walk from a lot to its child lots (one more recursive step) before going into batches. The backward trace walks up to the parent.
- Today a merge of lots happens only inside a batch (`batch_input`), and a split only into packs and pallets. Be ready to say so if asked.

**The method, every time:** (1) Is it a new *thing* (entity) or a new *fact about an existing thing* (attribute)? (2) What is its relationship, with must/may and one/many? (3) Does the new attribute depend on the whole key and nothing else (3NF)? (4) Which constraints, triggers and queries read the changed tables? (5) What happens to the existing rows (defaults, backfill)?
