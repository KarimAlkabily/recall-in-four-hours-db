# Normalization of Two Raw Forms

The brief asks for normalization steps for at least two raw forms, taken from unnormalized (UNF) to third normal form (3NF). We picked the two forms that start and end the recall chain:

1. **The supplier's delivery note**, the paper that arrives with the ingredients. It becomes Part 1's tables.
2. **The recall call sheet**, the sheet the recall team fills in while phoning distributors. It becomes Part 6's tables.

Notation: `Relation(key, other attributes)`. The **primary key is in bold**, FK marks a foreign key, and `{ ... }` is a repeating group.

The three normal forms, briefly:
- **1NF:** no repeating groups and no multi-valued cells; every row is identified by a key.
- **2NF:** 1NF, and no non-key attribute depends on only *part* of a composite key.
- **3NF:** 2NF, and no non-key attribute depends on another non-key attribute (no transitive dependency).

---

## Form 1: Supplier delivery note

### The raw form

```
 NILE MILLS                                   DELIVERY NOTE  DN-0412
 Tel 0100-000-0001   sales@nilemills.example  Date: 15 Nov 2026

 Line | Ingredient   | Allergens     | Lot code | Expiry      | Qty (kg)
 -----+--------------+---------------+----------+-------------+---------
  1   | Wheat flour  | Gluten        | NM-1115  | 15 May 2027 |   800
  2   | Sugar        | -             | NM-S-09  | 01 Dec 2028 |   500
  3   | Salt         | -             | L-100    | 05 Nov 2029 |   100
```

(The quantities and codes match lots 2, 5 and 15 in the sample data, gathered on one note for the example.)

### UNF

One record per delivery note, with the lines as a repeating group, and allergens as a list inside each line:

```
DeliveryNote( dn_no, dn_date, supplier_name, supplier_phone, supplier_email,
              { line_no, ingredient_name, { allergen_name }, supplier_lot_code,
                expiry_date, quantity_kg } )
```

It breaks 1NF twice: the lines repeat, and a line's allergens are several values in one cell (milk chocolate carries milk *and* soy).

### 1NF: remove the repeating groups

Each line becomes its own row, keyed by the note and the line number. The allergen list cannot stay in one cell; it belongs to the ingredient rather than the line, so it goes to a relation of its own with one row per (ingredient, allergen):

```
DeliveryLine( **dn_no, line_no**, dn_date, supplier_name, supplier_phone, supplier_email,
              ingredient_name, supplier_lot_code, expiry_date, quantity_kg )

IngredientAllergen( **ingredient_name, allergen_name** )
```

Functional dependencies in `DeliveryLine`:

- `dn_no` → `dn_date, supplier_name`
- `supplier_name` → `supplier_phone, supplier_email`
- `dn_no, line_no` → `ingredient_name, supplier_lot_code, expiry_date, quantity_kg`

### 2NF: remove partial dependencies

`dn_date` and `supplier_name` depend on `dn_no` alone, only part of the key `(dn_no, line_no)`. Through `supplier_name`, so do the phone and e-mail. They move to a relation keyed by `dn_no`:

```
DeliveryNote( **dn_no**, dn_date, supplier_name, supplier_phone, supplier_email )
DeliveryLine( **dn_no** FK, **line_no**, ingredient_name, supplier_lot_code, expiry_date, quantity_kg )
IngredientAllergen( **ingredient_name, allergen_name** )
```

`IngredientAllergen` has no non-key attributes, so it is already in 2NF and 3NF.

### 3NF: remove transitive dependencies

In `DeliveryNote`, `dn_no` → `supplier_name` → `supplier_phone, supplier_email`. The phone depends on the supplier, not on the note, so it would be repeated on every note and could disagree between them. Supplier becomes its own relation. Ingredient and allergen names become master lists, so a spelling is stored once:

```
Supplier( **supplier_id**, name, phone, email )
Ingredient( **ingredient_id**, name UNIQUE )
Allergen( **allergen_id**, name UNIQUE )
IngredientAllergen( **ingredient_id** FK, **allergen_id** FK )
DeliveryNote( **dn_no**, dn_date, supplier_id FK )
DeliveryLine( **dn_no** FK, **line_no**, ingredient_id FK, supplier_lot_code, expiry_date, quantity_kg )
```

### From 3NF to our tables: one decision

We asked the client (question 16 in the solution document) whether they need the delivery note number. They need only the lot, because a recall names a lot and not a note. So `DeliveryNote` and `DeliveryLine` merge into one relation keyed by the lot. `dn_date` becomes the lot's `received_date`, and the supplier moves onto the lot:

```
ingredient_lot( **lot_id**, ingredient_id FK, supplier_id FK, supplier_lot_code,
                received_date, expiry_date, quantity, status,
                UNIQUE (supplier_id, ingredient_id, supplier_lot_code) )
```

This is still 3NF. Every attribute depends on the lot, the whole lot and nothing but the lot: each lot has its own received date. `status` is new; it is not on the paper form because it is the factory's own fact about the lot.

If the factory later needs the note number, `delivery_note` comes back as a table and `ingredient_lot` gets a `delivery_note_id` FK. `received_date` would then move to the note, because it would depend on the note and not on the lot.

**Result:** Part 1's five tables, `supplier`, `ingredient`, `allergen`, `ingredient_allergen` and `ingredient_lot`.

---

## Form 2: Recall call sheet (Part 6)

### The raw form

```
 RECALL RC-2026-002    Opened 19 Dec 2026 09:00 by Plant manager (K. Samir)   Deadline 13:00
 Lot: NM-1115, Wheat flour, from Nile Mills (received 15 Nov 2026)
 Reason: Metal fragments in wheat flour lot NM-1115

 Distributor             | Dist. city | Shop             | Shop address          | Affected | Told at | How   | Confirmed | Returned
 ------------------------+------------+------------------+-----------------------+----------+---------+-------+-----------+---------
 Nile Fresh Distribution | Cairo      | Seoudi Market    | Zamalek, Cairo        |   8      | 10:15   | phone | 11:00     |   8
                         |            | Seoudi Market    | Maadi, Cairo          |   3      | 10:20   | phone | 12:30     |   3
 Canal Trading Co        | Ismailia   | Carrefour        | City Stars, Nasr City |   3      | 11:40   | email |           |
                         |            | Abou Ahmed Kiosk | Zamalek, Cairo        |   2      | 14:05   | sms   | 15:00     |   2
 Delta Foods Logistics   | Mansoura   | Seoudi Market    | Zamalek, Cairo        |   1      |         |       |           |
```

(These are the sample data's rows for recall 2: the affected counts come from Part 6 Q1 and the rest from `recall_notice`. The last row is the distributor that was never told, which Part 6 Q4 finds.)

### UNF

```
RecallSheet( recall_code, opened_at, opened_by, reason,
             supplier_lot_code, ingredient_name, supplier_name, lot_received_date,
             { distributor_name, distributor_city,
               { shop_name, shop_address, affected_packs,
                 notified_at, channel, acknowledged_at, packs_returned } } )
```

Two nested repeating groups: distributors per recall, and shops per distributor.

### 1NF: remove the repeating groups

One row per recall, distributor and shop. A shop is identified by name *and* address, since Seoudi Market has two branches:

```
RecallLine( **recall_code, distributor_name, shop_name, shop_address**,
            opened_at, opened_by, reason,
            supplier_lot_code, ingredient_name, supplier_name, lot_received_date,
            distributor_city,
            affected_packs, notified_at, channel, acknowledged_at, packs_returned )
```

Functional dependencies:

- `recall_code` → `opened_at, opened_by, reason, supplier_lot_code, supplier_name, ingredient_name`
- `supplier_name, ingredient_name, supplier_lot_code` → `lot_received_date`
- `distributor_name` → `distributor_city`
- `recall_code, distributor_name, shop_name, shop_address` → `notified_at, channel, acknowledged_at, packs_returned`

**`affected_packs` is removed here rather than normalized.** It is not a fact anyone reports; it is calculated from the trace (lot → batches, through rework → packs → pallets → shipments → shops). Storing it would create a copy that goes stale the moment a pallet record is corrected. In the database it comes from the function `recall_scope(lot)` and is shown by Part 6 Q1.

### 2NF: remove partial dependencies

The recall facts depend on `recall_code` alone, and the distributor's city on `distributor_name` alone. Both are parts of the key, so both move out. The shop has no attributes beyond its key, but it becomes a relation too, so that a notice can only name a shop that exists:

```
Recall( **recall_code**, opened_at, opened_by, reason,
        supplier_lot_code, ingredient_name, supplier_name, lot_received_date )
Distributor( **distributor_name**, distributor_city )
Shop( **shop_name, shop_address** )
Notice( **recall_code** FK, **distributor_name** FK, **shop_name, shop_address** FK,
        notified_at, channel, acknowledged_at, packs_returned )
```

### 3NF: remove transitive dependencies

In `Recall`, `recall_code` → `(supplier_name, ingredient_name, supplier_lot_code)` → `lot_received_date`. The received date describes the lot, not the recall, and two recalls of the same lot would repeat it. The lot is already a relation in Part 1, so `Recall` keeps only a reference to it. Then surrogate keys replace the long natural keys, following the team naming rule. The natural keys stay as `UNIQUE` constraints:

```
recall_action( **recall_action_id**, recall_code UNIQUE, lot_id FK, source,
               complaint_pack_id FK, opened_at, closed_at, reason, opened_by, notes )
distributor( **distributor_id**, name UNIQUE, location )
shop( **shop_id**, name, location, UNIQUE (name, location) )
recall_notice( **recall_notice_id**, recall_action_id FK, distributor_id FK, shop_id FK,
               notified_at, channel, acknowledged_at, packs_returned,
               UNIQUE (recall_action_id, distributor_id, shop_id) )
```

`source`, `complaint_pack_id`, `closed_at` and `notes` are not on the paper sheet. They came from client questions: how did the recall start, which pack was complained about, and when was it closed.

### Why the notice key has the distributor in it

A shortcut would be to key the notice by `(recall, shop)` and keep the distributor as an attribute. The sample data shows why that fails: Seoudi Market Zamalek received lot-2 packs from **Nile Fresh** and from **Delta Foods**, and each must be told separately, because each carries back its own packs. With `(recall, shop)` as the key, the second distributor's notice could not be recorded. So the distributor is part of what identifies a notice. In 3NF terms, `recall, shop` does not determine `distributor`.

**Result:** Part 6's `recall_action` and `recall_notice` tables, reusing `distributor` and `shop` from Part 5 and `ingredient_lot` from Part 1.
