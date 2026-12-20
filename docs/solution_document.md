# Recall in Four Hours: Solution Document

Information Modelling project, Idea 1: *Recall in Four Hours: A Food Factory's Lot Genealogy*. Six members, one database: PostgreSQL 16, 22 tables in 3NF, 45 queries, every script in `sql/` and every output in `outputs/`.

This document is deliverable 1 of the brief. The other deliverables are:

| Deliverable | Where |
| --- | --- |
| 1. Solution document | this file |
| 2. Database design: conceptual E-R and logical model | `diagrams/ER_conceptual_parts1-6.png`, `diagrams/ER_logical_parts1-6.png` |
| 2. Database design: normalization of two raw forms | `docs/normalization.md` |
| 2. Database design: runnable DDL | `sql/part1_...` to `sql/part6_...`, or all at once with `sql/run_all.sql` |
| 3. Problems faced | `docs/problems_log.md` |
| 4. Data and queries, with saved results | the same scripts; outputs in `outputs/` |
| Bonus: system design | `docs/system_design.md` |

## 1. The business problem in our own words

A biscuit factory buys ingredients (flour, butter, hazelnuts, chocolate and so on) from suppliers. Each delivery is a **lot** with the supplier's own lot code. Lots are mixed into **production batches** of dough by a **recipe**, and recipes change over time, so a batch has to remember the exact **version** of the recipe it used. Leftover dough from one batch is sometimes **reworked** into a later batch, so one lot can reach batches that never received it directly. Each batch is filled into individually coded **packs**, packs are stacked on **pallets**, and pallets leave in **shipments** handed to **distributors**, who deliver each pallet to one **shop**.

Two questions have to be answered fast:

1. **Forward:** a supplier says lot L is contaminated. Which products, in which shops, are affected, and who must be told? The factory has four hours.
2. **Backward:** a customer complains about pack P. Which lots went into it, and from which suppliers?

Both questions walk the same chain, lot, batch (with rework), pack, pallet, shipment, shop, in opposite directions. The factory also needs a record of what it *did* about a problem: when a lot was quarantined and released, when a recall was opened, who was told and when, and whether that was inside four hours.

## 2. Questions we asked the client, and what we assumed

The brief asks for at least 10 questions. Where the story does not answer one, the assumption we built on is in the right-hand column.

| # | Question to the client | What we assumed |
| --- | --- | --- |
| 1 | Is a lot code unique across all suppliers? | No. It is unique only per supplier and ingredient; two suppliers can both send `L-100`. |
| 2 | Can one ingredient carry more than one allergen? | Yes. Milk chocolate carries milk and soy, so allergens are a many-to-many list, not a column. |
| 3 | When a recipe changes, do you still need the old formula? | Yes, forever. A change makes a new version with its own dates; the old one is never edited. |
| 4 | Can two versions of one recipe be in force on the same day? | No. The database refuses overlapping date ranges. |
| 5 | Does one batch always follow exactly one recipe version? | Yes. Recipe quantities are stored per 100 kg of dough, so any batch size works. |
| 6 | Is rework always from an earlier batch into a later one, and can it go round in a circle? | Always earlier (or the same day) into later, and never in a circle. The database refuses both. |
| 7 | Do you trace single packs, or only packing runs? | Single packs. A complaint quotes the code printed on one pack. |
| 8 | Can one batch be packed into different sizes? | Yes. `PB-001` is packed as 200 g and 400 g. |
| 9 | Can a pallet mix batches or products? | Yes, and a pack stands on at most one pallet. |
| 10 | Can a pallet be split between shops or shipments? | No. A pallet is labelled for one shop before it leaves and travels in one shipment. |
| 11 | Who do you call in a recall: the shop or the distributor? | The distributor, about each shop it delivered affected packs to. |
| 12 | Does one recall ever cover two lots? | No. Two contaminated lots are two recalls, each with its own four-hour clock. |
| 13 | When does the four hours start, and is it measured in hours? | From the moment the recall is opened, measured as a timestamp. |
| 14 | Can a lot be quarantined more than once? | Yes. Lot 2 was held on intake, released, and held again in December. |
| 15 | Can a recall or quarantine record be deleted or corrected afterwards? | No. It can only be closed, once. A mistake is corrected by a new row with a note. |
| 16 | Do you need the delivery note number, or only the lot? | Only the lot. Received date and supplier are stored on the lot (see `docs/normalization.md`, form 1). |
| 17 | Do you record the moment a shop receives a pallet? | Not yet. Only the date the shipment left. |

Further assumptions:

- Quantities are in kg for ingredients and dough, and grams for a pack's net weight.
- The best-before date is printed on the pack and stored as printed, not recalculated.
- A consumed lot stays consumed. A quarantine on it is kept as history only.
- A notice to a shop that was not affected is allowed (a precaution). It is reported, not refused.

## 3. Entity classes

For every entity class: what makes something an instance, and what tells two instances apart (the identifier). Every table has a surrogate key (`<table>_id`) except where noted; the "tells them apart" column gives the natural key the business uses.

### Part 1: Supply

| Entity | An instance is... | Two instances differ by... |
| --- | --- | --- |
| `supplier` | a company that delivers ingredients to the factory | `supplier_id`. Two suppliers can share a name, so the name is not a key. |
| `ingredient` | one raw material the factory buys, such as wheat flour | its name, which is unique |
| `allergen` | one allergen that must be declared on a label, such as gluten | its name, which is unique |
| `ingredient_allergen` | the fact that one ingredient contains one allergen | the pair (ingredient, allergen), which is its primary key |
| `ingredient_lot` | one delivery of one ingredient from one supplier, under the supplier's lot code | (supplier, ingredient, supplier lot code). `lot_id` is the surrogate key. |

### Part 2: Recipes

| Entity | An instance is... | Two instances differ by... |
| --- | --- | --- |
| `recipe` | one product formula, such as Butter Biscuit | its name, which is unique |
| `recipe_version` | one dated, unchangeable edition of a formula | (recipe, version number), and no two versions of a recipe overlap in time |
| `recipe_version_ingredient` | one ingredient line of one version, in kg per 100 kg of dough | (version, ingredient) |

### Part 3: Production

| Entity | An instance is... | Two instances differ by... |
| --- | --- | --- |
| `production_batch` | one batch of dough mixed on one day from one recipe version | the batch code printed on the factory sheet, which is unique. `batch_id` is the surrogate key. |
| `batch_input` | the kg of one lot used in one batch | (batch, lot) |
| `rework` | one transfer of leftover dough from one batch into a later batch | `rework_id`. The same pair of batches could exchange dough twice. |

### Part 4: Finished goods

| Entity | An instance is... | Two instances differ by... |
| --- | --- | --- |
| `product` | one sellable pack size of one recipe (a SKU) | its SKU code, which is unique |
| `pack` | one physical consumer pack with its own printed code | its pack code, which is unique |
| `pallet` | one physical pallet with a label | its pallet code, which is unique |
| `pallet_pack` | the fact that one pack stands on one pallet | the pack, which is unique (a pack is on at most one pallet) |

### Part 5: Distribution

| Entity | An instance is... | Two instances differ by... |
| --- | --- | --- |
| `shop` | one outlet at one address | (name, location). Seoudi Market has two branches. |
| `distributor` | a company that carries shipments to shops | its name, which is unique |
| `shipment` | one load handed to one distributor on one date | `shipment_id`. A distributor can take two loads on the same day. |
| `shipment_pallet` | the fact that one pallet left in one shipment for one shop | the pallet, which is its primary key (a pallet ships once) |

### Part 6: Quarantine and recall

| Entity | An instance is... | Two instances differ by... |
| --- | --- | --- |
| `quarantine_action` | one period during which one lot was blocked from use, with its reason and outcome | `quarantine_action_id`. A lot can be quarantined several times, but only one can be open. |
| `recall_action` | one official recall of everything made from one lot, opened at a moment in time | its recall code, such as `RC-2026-002`, which is unique |
| `recall_notice` | the fact that one distributor was told to pull the affected packs it delivered to one shop, in one recall | (recall, distributor, shop) |

## 4. Relationships, each as two sentences

"Must" means the database refuses a row without it (`NOT NULL` foreign key). "May" means zero is allowed.

**Supply**

1. Each supplier *may* deliver one or more ingredient lots. Each ingredient lot *must* be delivered by exactly one supplier.
2. Each ingredient *may* arrive as one or more lots. Each lot *must* be of exactly one ingredient.
3. Each ingredient *may* contain one or more allergens. Each allergen *may* be contained in one or more ingredients. (Many-to-many, through `ingredient_allergen`.)

**Recipes**

4. Each recipe *may* have one or more versions. Each version *must* belong to exactly one recipe. (The business says every recipe has at least one version; the database cannot refuse a recipe inserted before its first version, so this is kept by the load order.)
5. Each recipe version *may* list one or more ingredients. Each ingredient *may* be listed in one or more recipe versions. (Many-to-many, through `recipe_version_ingredient`, with the quantity.)

**Production**

6. Each recipe version *may* be used by one or more production batches. Each batch *must* be made from exactly one recipe version.
7. Each production batch *may* use one or more ingredient lots. Each lot *may* go into one or more batches. (Many-to-many, through `batch_input`, with the kg used.)
8. Each production batch *may* give leftover dough in one or more rework transfers. Each rework transfer *must* come from exactly one batch.
9. Each production batch *may* receive dough in one or more rework transfers. Each rework transfer *must* go into exactly one batch, which is not the batch it came from.

**Finished goods**

10. Each recipe *may* be sold as one or more products. Each product *must* be made from exactly one recipe.
11. Each production batch *may* be filled into one or more packs. Each pack *must* be filled from exactly one batch.
12. Each product *may* be packed as one or more packs. Each pack *must* be exactly one product.
13. Each pallet *may* hold one or more packs. Each pack *may* stand on at most one pallet. (Through `pallet_pack`, with `UNIQUE (pack_id)`.)

**Distribution**

14. Each distributor *may* receive one or more shipments. Each shipment *must* be handed to exactly one distributor.
15. Each shipment *may* carry one or more pallets. Each pallet *may* leave in at most one shipment. (Through `shipment_pallet`, keyed by the pallet.)
16. Each shop *may* receive one or more pallets. Each shipped pallet *must* go to exactly one shop.

**Quarantine and recall**

17. Each ingredient lot *may* be held by one or more quarantine actions, of which at most one is open. Each quarantine action *must* hold exactly one lot.
18. Each ingredient lot *may* be recalled by one or more recall actions. Each recall action *must* recall exactly one lot.
19. Each pack *may* be the complaint behind one or more recall actions. Each recall action *may* name at most one complaint pack, and *must* name one exactly when its source is a customer complaint.
20. Each recall action *may* send one or more recall notices. Each notice *must* belong to exactly one recall action.
21. Each distributor *may* be sent one or more recall notices. Each notice *must* be sent to exactly one distributor.
22. Each shop *may* be the subject of one or more recall notices. Each notice *must* be about exactly one shop.

## 5. Design decisions and the alternatives we rejected

The full argument for each decision is in `README.md`, "Design decisions worth defending". In short:

| # | Decision | Alternative rejected | Why |
| --- | --- | --- | --- |
| 1 | A recipe change is a new `recipe_version` row | Editing the recipe in place | Editing destroys the record of what was in a batch on the day it was made. |
| 2 | Overlapping versions are refused by an exclusion constraint | A convention, or a trigger | "Which version was in force on day D" must have one answer, and a constraint cannot be forgotten. |
| 3 | `effective_to IS NULL` means still in force | A far-future date such as 9999-12-31 | NULL says "unknown end" honestly and needs no guess. |
| 4 | Recipe quantities are kg per 100 kg of dough | kg per batch | One formula then fits every batch size. |
| 5 | Allergens come from the ingredients, never copied onto the recipe | An allergen column on the recipe | A correction made once on the ingredient fixes every recipe that uses it. |
| 6 | Lot code unique per supplier and ingredient | Unique across all suppliers | Two suppliers really do use the same code. |
| 7 | Lot status is a closed list of four values | Free text | A typo in a status would hide a lot from a recall. |
| 8 | A batch stores the recipe version, not the recipe | Look the version up by date later | A backdated version would silently change history. |
| 9 | Rework is one table with two references to the batch | Two tables, or a self-referencing column on the batch | A batch can give and receive dough several times; a chain of rows is traced by one recursive query. |
| 10 | A pack stores both its batch and its product | Product stored on the batch | One batch is packed in two sizes. |
| 11 | One row per individual pack | One row per packing run with a quantity | A complaint quotes one pack's code. |
| 12 | Best-before date stored as printed | Computed from shelf life | Shelf life can change; the printed date cannot. |
| 13 | `UNIQUE (pack_id)` in `pallet_pack` | An unrestricted many-to-many | A pack is physically on one pallet. |
| 14 | Traces have no depth limit, only a cycle guard | A fixed depth limit | A limit returned no rows on a long chain, the worst possible recall answer. |
| 15 | `shipment_pallet` keyed by the pallet, plus a trigger against moving it after departure | Shipment lines with pack quantities | A pallet is labelled for one shop and never split. |
| 16 | No "partially shipped" state | A status column | A pallet is shipped or not; "partially affected" is the real question (Part 5 Q2). |
| 17 | The shipment carries the distributor, the pallet carries the shop | Shop on the shipment | One truck delivers to several shops. |
| 18 | Quarantine and recall are history tables, kept in step with the lot status by a trigger | More status columns on the lot | Columns keep only the last quarantine; lot 2 has two. |
| 19 | History is never deleted or rewritten, only closed once | Free updates | An editable recall record is worth nothing to an inspector. |
| 20 | One recall is about one lot, timed with a timestamp | A recall-to-lot table; a date | Each recall has its own four-hour clock, and a date cannot tell 10:00 from 14:05. |
| 21 | A notice is per distributor and shop, and the affected pack count is never stored | A notice per shop; a stored count | One shop can be served by two distributors; a stored count goes stale (3NF). |
| 22 | Part 6 adds guards on Parts 3 and 5 so quarantined lots cannot be used and recalled pallets cannot ship | Reporting the mistakes only | A report after the fact does not stop the next mistake. |

**What is enforced where.** A rule that looks at one row is a `CHECK` or a key. A rule that looks at other tables is a trigger when breaking it must be impossible (rework into an earlier batch, moving a delivered pallet, closing a recall with a shop not told). It is a row in a `v_partN_data_checks` view when a person may have a good reason to break it (a precautionary notice to a shop that was not affected). Every view returns 0 rows on clean data.

## 6. Sample data and awkward cases

There are 292 rows across 22 tables: 19 lots, 50 recipe lines, 42 batch inputs, 32 packs, 31 pallet-pack rows, 13 shipped pallets, and so on (full counts at the end of `outputs/output_run_all.txt`). Every main table has at least 15 rows or is a small master list. The awkward cases are deliberate:

- **Supply:** a supplier with no lots and no contact details; the same lot code `L-100` from two suppliers; an ingredient (vanilla) that is in a recipe but was never delivered; milk chocolate with two allergens; quarantined, rejected and consumed lots.
- **Recipes:** a version that swapped margarine for butter; open-ended versions.
- **Production:** rework chains, so lot 2 reaches `PB-005` and `PB-006` without going into them directly.
- **Finished goods and distribution:** one batch packed in two sizes; a pack on no pallet; an empty pallet; a pallet that mixes batches; a pallet that never shipped; a shop served by two distributors.
- **Recall:** lot 2 quarantined twice; hazelnut lot 4 used while quarantined; a recall where one distributor was told late and one was never told; a recall that started from a customer complaint; a recall on a lot that reached no shop, closed with no notices.

## 7. The required queries

The brief lists four queries for Idea 1. Each is answered on the sample data, and its output is saved:

| Required query | Where | Result on the sample data |
| --- | --- | --- |
| All pallets that contain any flour from lot L (forward trace) | Part 4 Q1, for wheat flour lot 2 | 9 pallets, 6 of them reached only through rework |
| All lots that went into pack P (backward trace) | Part 4 Q5, for pack `PK-000023` | 14 lots, each with its number of rework steps |
| Recipes that use a given allergen, per version | Part 2 Q1, for Milk | 6 rows: each recipe version that contains milk, with the ingredient that carries it |
| Total rework quantity per batch | Part 3 Q1 | 6 batches, kg given and kg received |

The project's name question, "from lot L to every distributor, shop and quantity in four hours", is Part 6 Q1. The other 40 queries are listed by part in `README.md`.

## 8. Who did what

| Part | Scope | Owner |
| --- | --- | --- |
| 1 | Supply: suppliers, ingredients, lots, allergens | Member 1 |
| 2 | Recipes and versions | Member 2 |
| 3 | Production batches, batch inputs, rework | Member 3 |
| 4 | Products, packs, pallets, forward and backward traces | Member 4 |
| 5 | Shops, distributors, shipments | Member 5 |
| 6 | Quarantine and recall actions, the four-hour report, and merging the project | Member 6 |

## 9. Sources and tools

- The course brief: *Information Modelling Project* and its bonus section.
- PostgreSQL 16 documentation, for exclusion constraints (`btree_gist`), recursive CTEs, partial unique indexes and trigger firing order.
- diagrams.net (draw.io) for the E-R diagrams.
- An AI assistant (Claude) helped draft parts of the Part 6 scripts and of this document. Every statement and query was run, checked against its saved output, and can be explained by the team, as the brief's rule 3 requires.
