# Bonus: System Design for Recall in Four Hours

This is how our database would become a real application. Every service owns tables from our E-R model, and the design is built around the critical flow of Idea 1: **trace a contaminated lot to every pallet and distributor, and send the recall**, inside four hours.

The diagrams are written in Mermaid, which GitHub draws directly. For the printed document, the same diagrams can be exported to images from [mermaid.live](https://mermaid.live).

---

## 1. Services and the tables they own

We have six services, split by business area, not one per table. Each of our 22 tables has exactly one owner. A seventh service, Notification, owns no table from the E-R model; it keeps only its own delivery log.

| Service | Responsibility (one sentence) | Main operations |
| --- | --- | --- |
| **Supply** | Knows who supplies what, and every lot that arrived, with its allergens and status. | register supplier, receive lot, set lot status, list allergens of an ingredient |
| **Recipe** | Keeps every formula and its dated, unchangeable versions. | create recipe, publish new version, get version in force on a date, allergen declaration per version |
| **Production** | Records every batch, the lots it used and the rework it gave or received. | start batch, record lot used, record rework, trace lot → batches |
| **Packing & Warehouse** | Records products, individual packs and the pallets they stand on. | define SKU, record pack, put pack on pallet, look up pack by printed code |
| **Distribution** | Records shops, distributors and which shipment took which pallet to which shop. | register shop or distributor, plan shipment, load pallet, dispatch shipment |
| **Quality & Recall** | Holds lots in quarantine, opens and closes recalls, works out who must be told, and keeps the four-hour clock. | place or release quarantine, open recall, recall report, record notice, record acknowledgement, close recall |
| **Notification** | Delivers a recall notice to a distributor by phone task, SMS, e-mail or visit task, and reports back. | send notice, report delivery |

| Table | Owner service |
| --- | --- |
| `supplier`, `ingredient`, `allergen`, `ingredient_allergen`, `ingredient_lot` | Supply |
| `recipe`, `recipe_version`, `recipe_version_ingredient` | Recipe |
| `production_batch`, `batch_input`, `rework` | Production |
| `product`, `pack`, `pallet`, `pallet_pack` | Packing & Warehouse |
| `shop`, `distributor`, `shipment`, `shipment_pallet` | Distribution |
| `quarantine_action`, `recall_action`, `recall_notice` | Quality & Recall |
| *(none: its own `delivery_log` only)* | Notification |

The services follow the six parts of the project. That is deliberate: each part was already one business area with few links to the others, and the links between parts became the links between services.

---

## 2. Architecture diagram

Solid arrows are **synchronous** calls (REST request and response). Dashed arrows are **asynchronous** events through the message broker. Every arrow is labelled with what it carries.

```mermaid
flowchart TB
    subgraph Clients
        direction LR
        WEB["Web app<br/>QA, recall team, planners"]
        MOB["Mobile app<br/>warehouse scanners, distributors"]
        ADM["Admin console"]
    end

    IDP[("Identity provider<br/>OpenID Connect")]
    GW["API Gateway<br/>token check, routing, rate limit"]

    subgraph S1["Supply"]
        SUP["Supply service"] --- DB1[("Supply DB")]
    end
    subgraph S2["Recipe"]
        REC["Recipe service"] --- DB2[("Recipe DB")]
    end
    subgraph S3["Production"]
        PRO["Production service"] --- DB3[("Production DB")]
    end
    subgraph S4["Packing & Warehouse"]
        PCK["Packing service"] --- DB4[("Packing DB")]
    end
    subgraph S5["Distribution"]
        DIS["Distribution service"] --- DB5[("Distribution DB")]
    end
    subgraph S6["Quality & Recall"]
        QR["Quality & Recall service"] --- DB6[("Recall DB<br/>+ genealogy copy")]
        QR --- CACHE[("Cache<br/>recall reports")]
    end
    subgraph S7["Notification"]
        NOT["Notification service"] --- DB7[("Delivery log")]
    end

    BUS{{"Message broker"}}
    SMS["SMS / e-mail gateway"]
    FILES[("File storage<br/>recall letters, complaint photos")]

    Clients -- "HTTPS + token" --> GW
    Clients -- "sign in" --> IDP
    GW -- "verify token" --> IDP
    GW -- "REST, routed by path" --> S1 & S2 & S3 & S4 & S5 & S6

    PRO -- "REST: is lot usable on this date?" --> QR
    PRO -- "REST: version in force on this date?" --> REC
    DIS -- "REST: is pallet under open recall?" --> QR
    QR -- "store recall letter" --> FILES
    NOT -- "send SMS / e-mail" --> SMS

    PRO -. "LotUsedInBatch, ReworkRecorded" .-> BUS
    PCK -. "PackRecorded, PackPalletised" .-> BUS
    DIS -. "PalletShipped" .-> BUS
    QR -. "QuarantinePlaced, RecallOpened, NoticeRequested" .-> BUS
    NOT -. "NoticeDelivered, NoticeFailed" .-> BUS
    BUS -. "genealogy events, NoticeDelivered" .-> QR
    BUS -. "QuarantinePlaced / Released, LotRejected" .-> SUP
    BUS -. "NoticeRequested" .-> NOT
```

**External systems:** the identity provider (sign-in and roles), the SMS and e-mail gateway (notices), and file storage (recall letters for shops, photos of a complained-about pack). Maps and payments are not needed in this story.

**Datastores:** one PostgreSQL database per service, drawn inside each service's box. The tables are exactly our scripts, split by owner. The cache holds a finished recall report for a few minutes, so the dashboard can be refreshed every few seconds during a recall without re-running the trace.

---

## 3. Communication between services: the forward trace across two services

**The query:** *"All pallets that contain any flour from lot L"* (the brief's forward trace; our Part 4 Q1, and the core of Part 6 Q1).

It needs data from two services. **Production** owns `batch_input` and `rework` (lot → batches, including through rework). **Packing & Warehouse** owns `pack` and `pallet_pack` (batch → packs → pallets). For the full recall it also needs **Distribution** (pallet → shipment → shop → distributor).

**Option A: one service calls the others.** Quality & Recall asks Production for the batches of lot L, then asks Packing for the packs and pallets of those batches, then asks Distribution for where the pallets went. Each step is a REST call. *Problem:* if any one of the three services is down, the recall report cannot be made, and that is exactly when the four hours are running.

**Option B (our choice): keep a copy of the data.** Quality & Recall keeps a read-only **genealogy copy**: the columns it needs from `batch_input`, `rework`, `pack`, `pallet_pack` and `shipment_pallet`, plus the distributor of each shipment. It is filled by events: `LotUsedInBatch`, `ReworkRecorded`, `PackRecorded`, `PackPalletised` and `PalletShipped`. The trace then runs inside one database with the same recursive SQL as `recall_scope(lot)`, in one query, even if Production, Packing and Distribution are all offline.

- *Cost:* the copy can be a few seconds behind. The report shows the time of the last event received. A pallet shipped in the last few seconds appears on the next refresh.
- *Owner rule kept:* the copy is read-only. Production still owns `batch_input`; Quality & Recall only reads its copy.

**Who talks directly (request and response):**
- Production → Quality & Recall: "Is lot 4 usable for a batch on 10 Dec?" The answer is needed before the batch is saved. This is our `batch_input_validate_quarantine` trigger, moved into a service call.
- Distribution → Quality & Recall: "Does pallet 12 hold packs under an open recall?" Needed before the pallet is loaded. This is our `shipment_pallet_validate_recall` trigger.
- Production → Recipe: "Which version of Butter Biscuit is in force on 10 Dec?" (Part 2 Q3).

**Who sends events:**
- `QuarantinePlaced`, `QuarantineReleased`, `LotRejected` (Quality & Recall → Supply, which updates `ingredient_lot.status`; our `quarantine_action_sync` trigger, made asynchronous).
- The genealogy events listed above (Production, Packing and Distribution → Quality & Recall).
- `NoticeRequested` (Quality & Recall → Notification), then `NoticeDelivered` or `NoticeFailed` back.

---

## 4. Design patterns

Four architectural patterns and four object-oriented ones. Each solves a problem from our story.

### Architectural patterns

| Pattern | Problem in our story | Where |
| --- | --- | --- |
| **API Gateway** | Seven services, three kinds of client, and a distributor must never reach the Production service. | One entry point that checks the token and routes by path (`/recalls/**` → Quality & Recall). |
| **Database per Service** | Part 5's reset could break Part 6's foreign keys (problems log 2 and 3). Shared tables couple teams. | Each service owns its tables; others read through its API or through events. |
| **Publish-Subscribe** | When a lot is quarantined, Supply (status), the recall dashboard and the planners all need to know, and the quarantine should not wait for them. | The message broker. `QuarantinePlaced` is published once and every subscriber gets it. |
| **CQRS read model** | The recall trace needs data from three services and must work while they are down (section 3). | The genealogy copy inside Quality & Recall, separate from the services that write the data. |

### Object-oriented patterns

**Strategy: how a notice is delivered.** `recall_notice.channel` is phone, e-mail, SMS or visit. Each needs a different way to send, and the four-hour clock is the same. The Notification service picks a strategy object by channel, and adding WhatsApp later means adding one class.

```mermaid
classDiagram
    class NoticeSender {
        <<interface>>
        +send(notice) DeliveryResult
    }
    class PhoneTaskSender {
        +send(notice) DeliveryResult
    }
    class EmailSender {
        +send(notice) DeliveryResult
    }
    class SmsSender {
        +send(notice) DeliveryResult
    }
    class VisitTaskSender {
        +send(notice) DeliveryResult
    }
    class NotificationService {
        -senders Map
        +deliver(notice)
    }
    NoticeSender <|.. PhoneTaskSender
    NoticeSender <|.. EmailSender
    NoticeSender <|.. SmsSender
    NoticeSender <|.. VisitTaskSender
    NotificationService --> NoticeSender : chooses by channel
```

**State: the life of a recall and a quarantine.** A recall is open or closed, and a quarantine is open, released or rejected. What is allowed depends on the state. A closed recall refuses every change. An open one can take notices, and can close only when every affected distributor/shop pair has been told. These are the rules our triggers 3b and 3c enforce in the database; in the service each state is a class.

```mermaid
classDiagram
    class Recall {
        -state RecallState
        +recordNotice(notice)
        +close(closedAt)
    }
    class RecallState {
        <<interface>>
        +recordNotice(recall, notice)
        +close(recall, closedAt)
    }
    class OpenRecall {
        +recordNotice(recall, notice)
        +close(recall, closedAt)
    }
    class ClosedRecall {
        +recordNotice(recall, notice)
        +close(recall, closedAt)
    }
    Recall --> RecallState
    RecallState <|.. OpenRecall
    RecallState <|.. ClosedRecall
```

`OpenRecall.recordNotice` saves the notice; `OpenRecall.close` succeeds only when no affected pair is missing a notice. `ClosedRecall` refuses both.

**Composite: the genealogy of a pack.** A batch contains lots *and* dough from other batches, which themselves contain lots and other batches. "Which lots are in this pack?" is the same question at every level. Composite lets the backward trace (Part 4 Q5) treat a lot (leaf) and a batch (composite) the same way.

```mermaid
classDiagram
    class GenealogyNode {
        <<interface>>
        +lots() LotSet
        +allergens() AllergenSet
    }
    class LotNode {
        +lots() LotSet
    }
    class BatchNode {
        -inputs GenealogyNode[]
        +lots() LotSet
    }
    class PackNode {
        -batch BatchNode
        +lots() LotSet
    }
    GenealogyNode <|.. LotNode
    GenealogyNode <|.. BatchNode
    GenealogyNode <|.. PackNode
    BatchNode o-- GenealogyNode : lots and reworked batches
```

`LotNode.lots()` returns the lot itself; `BatchNode.lots()` returns the union of its inputs' lots; `PackNode.lots()` asks its batch.

**Factory Method: opening a recall from different sources.** A recall starts from a supplier notice, a customer complaint or an internal test. A complaint must name the pack, and the others must not; that is our `CHECK ((source = 'customer_complaint') = (complaint_pack_id IS NOT NULL))`. A complaint also runs the backward trace first, to find the lot. Each source has its own factory that builds a valid recall.

```mermaid
classDiagram
    class RecallFactory {
        <<abstract>>
        +open(request) Recall
        #build(request) Recall
    }
    class SupplierNoticeFactory {
        #build(request) Recall
    }
    class ComplaintFactory {
        #build(request) Recall
    }
    class InternalTestFactory {
        #build(request) Recall
    }
    RecallFactory <|-- SupplierNoticeFactory
    RecallFactory <|-- ComplaintFactory
    RecallFactory <|-- InternalTestFactory
```

`SupplierNoticeFactory` takes the lot from the supplier's notice; `ComplaintFactory` runs the backward trace from the pack and sets `complaint_pack_id`; `InternalTestFactory` takes the lot from the lab result.

---

## 5. The critical flow: trace a contaminated lot and send the recall

The QA manager learns that wheat flour lot `NM-1115` (lot 2) is contaminated, and opens recall `RC-2026-002` at 09:00. The deadline is 13:00.

```mermaid
sequenceDiagram
    autonumber
    actor QA as QA manager (web)
    participant GW as API Gateway
    participant QR as Quality & Recall
    participant DB as Recall DB (+ genealogy copy)
    participant BUS as Message broker
    participant SUP as Supply
    participant NOT as Notification
    actor DST as Distributor (mobile)

    QA->>GW: POST /recalls {lot 2, supplier_notice, reason}
    GW->>GW: check token: role = QA manager
    GW->>QR: open recall
    QR->>DB: BEGIN: insert recall_action (opened_at 09:00)<br/>insert quarantine_action (open)<br/>insert outbox events. COMMIT
    QR->>DB: recall_scope(lot 2): lot → batches (with rework) → packs → pallets → shops
    DB-->>QR: 20 packs: 17 at 4 shops via 3 distributors (5 pairs), 3 in the factory
    QR-->>GW: 201 Created + recall report
    GW-->>QA: report: call list and deadline 13:00
    QR-)BUS: QuarantinePlaced(lot 2), RecallOpened(RC-2026-002)
    BUS-)SUP: QuarantinePlaced → lot 2 status = quarantined
    loop each distributor/shop pair (5)
        QR-)BUS: NoticeRequested(pair, channel)
        BUS-)NOT: NoticeRequested
        NOT->>DST: SMS / e-mail / phone task
        NOT-)BUS: NoticeDelivered(pair, time)
        BUS-)QR: NoticeDelivered → insert recall_notice (notified_at)
    end
    DST->>GW: POST /notices/{id}/ack {packs_returned}
    GW->>QR: acknowledge (only the distributor's own notice)
    QR->>DB: update recall_notice (acknowledged_at, packs_returned)
    QA->>GW: POST /recalls/RC-2026-002/close
    GW->>QR: close
    QR->>DB: refused while a pair has no notice (e.g. Delta Foods / Seoudi Zamalek)
```

**What happens if one service is down:**

| Down | What happens | Why the recall still works |
| --- | --- | --- |
| **Notification** | `NoticeRequested` events wait in the broker queue. The dashboard shows the pairs still not notified and the time left (Part 6 Q4). | The QA team still has the call list and can phone the distributors directly, then record each call by hand as a `phone` notice. |
| **Supply** | The lot's status is updated when Supply comes back, because the event stays in the queue. | The quarantine itself is in Quality & Recall, and Production checks usability there, so lot 2 is already blocked from new batches. |
| **Production, Packing or Distribution** | New batches, packs or shipments cannot be recorded. | The trace uses the genealogy copy (section 3), so the recall report is still complete up to the last event received. |
| **Message broker** | Events are not lost: they are written to an *outbox* table in the same transaction as the recall, and sent when the broker returns. | The recall and its report are saved first, so the four-hour clock starts on time. |
| **Quality & Recall** | No recall can be opened. The gateway returns 503, and an alert pages the on-call engineer. | This is the one service the flow cannot do without, so it runs as two instances on a replicated database. |

---

## 6. Roles and security

| Role | Can see | Can do |
| --- | --- | --- |
| **Intake clerk** | suppliers, lots, allergens | receive lots, update supplier details |
| **Recipe technologist** | recipes, versions, allergens | publish a new version (never edit an old one) |
| **Production supervisor** | batches, lots in stock, versions | record batches, lots used, rework; blocked from quarantined or rejected lots |
| **Warehouse / shipping clerk** | packs, pallets, shipments | record packs and pallets, plan and dispatch shipments; blocked from recalled pallets |
| **QA manager** | everything, including the full trace | place and release quarantine, open and close recalls |
| **Recall coordinator** | recalls, the call list, notices | record notices by hand, chase unacknowledged ones; cannot open or close a recall |
| **Distributor** (external, mobile) | only its own notices, and only the shops and pack codes in them | acknowledge a notice, report packs returned |
| **Auditor / food-safety inspector** | everything, read-only, including all history | nothing; read and export only |
| **Admin** | users and roles | manage accounts; no business data changes |

**Where it is checked: three layers.**

1. **Identity provider:** sign-in, and a signed token that carries the user's roles. A distributor's token also carries its `distributor_id`.
2. **API Gateway:** coarse checks by route. Only QA manager may `POST /recalls`, distributors may reach only `/notices/**`, and auditors only `GET`.
3. **Each service:** fine-grained checks on the data. Quality & Recall refuses an acknowledgement unless the notice's `distributor_id` matches the token. The database keeps its own last line of defence: our triggers refuse deleting or rewriting quarantine and recall history whoever asks, so not even an admin with direct database access can quietly erase a recall.

Recall data shows which shops sold a contaminated product, so it is sensitive. A distributor sees only its own shops, and the full picture is visible only to QA and the auditor.
