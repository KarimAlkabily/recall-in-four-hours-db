# Problems Faced

This log covers real problems we hit while building the six parts (the brief asks for at least 5). For each one: what went wrong, why, how we fixed it, and what we learned. The last two are not fully solved, and we explain why.

| # | Part | Problem | Status |
| --- | --- | --- | --- |
| 1 | 4 | The backward trace returned nothing on a long rework chain | Fixed |
| 2 | 3 to 6 | Re-running a script with `DROP ... CASCADE` would silently delete later parts' foreign keys | Fixed |
| 3 | 4, 5 | A refused reset left some tables already dropped | Fixed |
| 4 | 5 | A key alone could not stop a delivered pallet being moved to another shop | Fixed |
| 5 | 6 | A rejected lot was still accepted into a new batch | Fixed |
| 6 | 6 | Releasing a quarantine turned a used-up lot back into "available" | Fixed |
| 7 | 6 | The new recall guard hid the earlier parts' own error messages | Fixed |
| 8 | 3 to 6 | Saved test outputs did not match when the tests were re-run later | Explained and documented |
| 9 | All | The database tools were not found on a team member's machine | Fixed |
| 10 | 5, 6 | A pallet shipped on the same day a recall opened cannot be judged late or on time | Not solved: explained |

---

### 1. The backward trace returned nothing on a long rework chain (Part 4)

- **What went wrong.** The first version of the backward trace (pack → batch → lots, following rework backwards) stopped after a fixed number of rework steps. On a test chain longer than that limit, it returned **no rows at all** instead of a partial answer.
- **Why.** The depth limit was there to stop the recursive query running forever if the rework data ever contained a loop. But it cut off legitimate long chains too, and the final step that joined to the lots was never reached.
- **How we fixed it.** We removed the depth limit and stopped loops another way. Each row carries the path of batches already visited (an array), and the recursion refuses to step into a batch that is already on the path. Part 3's rework triggers also refuse a rework that would close a circle, so the guard is a second line of defence.
- **What we learned.** In a recall, "no rows" looks like "nothing affected", which is the most dangerous wrong answer there is. A safety limit has to fail loudly, or not cut off real data at all.

### 2. `DROP ... CASCADE` would silently delete other parts' foreign keys (Parts 3 to 6)

- **What went wrong.** Parts 1 and 2 begin with `DROP TABLE IF EXISTS ... CASCADE` so they can be re-run. Copying that pattern into Part 3 would have meant that re-running Part 3 drops `production_batch` **and, without any message, every foreign key that Parts 4 to 6 point at it**.
- **Why.** `CASCADE` removes dependent objects without asking. A later part's table survives, but its link to the earlier table is gone, so bad data can enter it unnoticed.
- **How we fixed it.** Parts 3 to 6 have no `DROP` at all. Each has a separate `partN_reset.sql` that drops only its own objects, with a plain `DROP` and no `CASCADE`. If a later part still depends on it, the reset **stops with an error** instead of breaking the later part. Resets therefore run in reverse order: 6, 5, 4, 3.
- **What we learned.** A convenience that is safe for the first table in a chain is dangerous in the middle of the chain. An error is better than a silent repair.

### 3. A refused reset left some tables already dropped (Parts 4 and 5)

- **What went wrong.** `part4_reset.sql` first dropped its four tables one statement at a time. With Part 5 loaded, the drop of `pallet` was refused correctly, but `pallet_pack` and `pack` had already been dropped by the statements before it. The database was left half-reset.
- **Why.** Each `DROP` statement is its own transaction, so the earlier ones had already been committed when the later one failed.
- **How we fixed it.** Each reset now drops all its tables in **one** `DROP TABLE a, b, c, d` statement. A single statement either succeeds completely or changes nothing. The tests (for example Part 6 T32) check that a refused reset leaves every table in place.
- **What we learned.** If several changes only make sense together, they have to be one transaction. Check what is left after a failure, not only that it failed.

### 4. A key could not stop a delivered pallet being moved (Part 5)

- **What went wrong.** `shipment_pallet` is keyed by `pallet_id`, so a pallet can only appear once. But an `UPDATE` could still change that one row to another shipment or shop **after the truck had left**, rewriting where the goods actually went. During a recall, that would send the recall to the wrong shop.
- **Why.** Keys and `CHECK` constraints look at one row as it is now. They cannot compare the new value with the old one, or look up the shipment's date in another table.
- **How we fixed it.** A trigger, `trg_shipment_pallet_validate`, refuses moving the pallet to another shipment or shop, and refuses deleting the row, once the shipment date has been reached. While the load is still in the future it can be re-planned. Tests T12 to T16 in `part5_tests.sql` show both cases.
- **What we learned.** "Unique" and "unchangeable" are different rules. History that other people rely on needs a rule against rewriting it, not just against duplicating it.

### 5. A rejected lot was still accepted into a new batch (Part 6)

- **What went wrong.** The first Part 6 guard on `batch_input` refused a lot only while it was *under quarantine* on the batch's production date. A lot whose quarantine had **ended in rejection** (lot 17) was no longer "under quarantine", so the guard let it into a batch.
- **Why.** The guard looked only for an open quarantine period around the date. A rejected quarantine has a release date, so from that date on it looked like a lot that was free to use.
- **How we fixed it.** The guard also refuses a lot whose quarantine ended with outcome `rejected` on or before the batch date, with its own message ("was rejected on ..."). New test T21 puts rejected lot 17 into a batch and expects the refusal.
- **What we learned.** For every rule about a "state", test every way the state can end, not just the normal one. We found this in a review before submitting, not in the main tests, so the review was worth doing.

### 6. Releasing a quarantine made a used-up lot "available" again (Part 6)

- **What went wrong.** The trigger that keeps `ingredient_lot.status` in step with the quarantine history set the status to `available` whenever a quarantine was released. A lot that had already been **consumed** (fully used) would come back as `available`, and the factory would think it still had stock.
- **Why.** The trigger worked out the status from the quarantine history only. But "consumed" is a fact about stock, not about quarantine, and the history does not know about it.
- **How we fixed it.** The trigger leaves a `consumed` lot alone; the quarantine is still kept as history. The data-check view excludes consumed lots from the "status disagrees with history" check. New test T24 releases a quarantine on consumed lot 9 and checks it stays consumed.
- **What we learned.** When two tables share responsibility for one fact (Part 1 owns the status, Part 6 owns the history), decide which one wins in each case, and write that down (README decision 18).

### 7. The recall guard hid the earlier parts' own errors (Part 6)

- **What went wrong.** After Part 6 added its recall guard to `shipment_pallet`, inserting a duplicate pallet or a pallet for an unknown shop reported a *recall* error instead of the real key or foreign-key error. Part 5's own trigger was never reached either.
- **Why.** PostgreSQL runs a table's `BEFORE` triggers in **alphabetical order of their names**, and checks `NOT NULL`, primary and foreign keys only *after* all of them. The guard was first called `shipment_pallet_recall_guard`, which sorts before Part 5's `shipment_pallet_validate`, so it ran first and refused rows for the wrong reason.
- **How we fixed it.** We renamed both Part 6 guards `<table>_validate_<rule>` (`shipment_pallet_validate_recall`, `batch_input_validate_quarantine`), so they sort after each part's own trigger. The shipping guard also steps aside (lets the row through) when a key, `NOT NULL` or foreign key will refuse the row anyway. We re-ran Part 5's tests with Part 6 loaded: every test still fails with its own error, except the two that ship pallet 12, which the recall guard now correctly refuses.
- **What we learned.** Adding a rule to someone else's table changes their error messages, and the messages are part of how the system behaves. Run the earlier parts' tests again after adding to their tables.

### 8. Saved test outputs did not match when re-run later (Parts 3 to 6)

- **What went wrong.** Re-running an earlier part's test script on the finished six-part database gave output that differed from the saved file.
- **Why.** Each part's tests were written and captured right after that part was loaded. Later parts change the database those tests run on. Part 6's guard refuses pallet 12, and Part 5's reset test creates a stand-in `quarantine_action` table that Part 6 has since created for real. Some outputs were also captured without the error stream.
- **How we handled it.** This is how the tests were designed, not a bug, so we documented it instead of changing it. The README says each test script is meant to run right after its own part, and lists exactly which tests change when the later parts are loaded, and why.
- **What we learned.** A test's expected output depends on the state it runs in. Write that state down next to the test.

### 9. The database tools were not found on a team member's machine (all parts)

- **What went wrong.** After installing PostgreSQL 16 with `winget`, running `createdb recall` gave "The term 'createdb' is not recognized". Running it from inside the `sql` folder would also have broken the `\i` paths in `run_all.sql`.
- **Why.** The installer does not add `C:\Program Files\PostgreSQL\16\bin` to `PATH`, and `run_all.sql` loads the part scripts with paths relative to the repository root.
- **How we fixed it.** Add the `bin` folder to `PATH` for the session, and run the commands from the repository root (`docs/discussion_prep_member6.md` has the exact commands). Docker was considered and not used.
- **What we learned.** "It runs on my machine" includes the folder you run it from. The README now says where each command must be run.

### 10. A same-day shipment cannot be judged late or on time (Parts 5 and 6): not solved

- **What went wrong.** Part 6 Q9 lists affected pallets shipped *after* their recall was opened. A pallet that left on the **same day** the recall opened might have left before or after the recall, and we cannot tell which.
- **Why.** `shipment.shipment_date` is a `DATE` (Part 5's design, from the brief's "shipments"), while `recall_action.opened_at` is a `TIMESTAMP`. Comparing a day with a moment is only safe across different days.
- **Why we did not fix it.** Changing `shipment_date` to a timestamp would change Part 5's table, every Part 5 query and its saved outputs, for a case the sample data does not contain. We kept it as a known limit: Q9 counts only the days after the recall, and the limit is written in README decision 22.
- **What we learned.** When two parts meet, check that the units match: days against days, timestamps against timestamps. A real system would record the departure time; that would be our first change request.
