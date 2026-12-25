package com.edids.dispatch;

import com.edids.cash.ShopCashService;
import com.edids.catalog.BaseUnit;
import com.edids.common.ApiException;
import com.edids.inventory.InventoryService;
import com.edids.inventory.InventoryService.Ref;
import com.edids.notification.NotificationService;
import com.edids.request.BatchRequestService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.stream.Collectors;

/** Farm-to-retailer stock dispatch and receipt (SRS 3.5, Figure 2). */
@Service
public class DispatchService {
    private final JdbcClient db;
    private final InventoryService inv;
    private final NotificationService notify;
    private final BatchRequestService requests;
    private final ShopCashService cash;

    public DispatchService(JdbcClient db, InventoryService inv, NotificationService notify, BatchRequestService requests,
                           ShopCashService cash) {
        this.db = db; this.inv = inv; this.notify = notify; this.requests = requests; this.cash = cash;
    }

    /** A line is either a product quantity (system picks FEFO batches) or a specific batch (owner override). */
    public record Line(Long productId, Long batchId, @NotNull @Positive @Max(50_000_000) Integer qty) {}

    /** requestId: the accepted request of the shop that this dispatch answers, if any. */
    public record CreateReq(@NotNull Long retailerId, @NotEmpty @Size(max = 50) List<@Valid Line> lines,
                            @Size(max = 200) String vehicleOrNote, @Size(max = 300) String remarks, Boolean draft, Long requestId) {}

    public record ReceiveLine(@NotNull Long itemId, @NotNull @PositiveOrZero Integer receivedQty,
                              @PositiveOrZero Integer damagedQty, @PositiveOrZero Integer shortQty) {}

    /** cash: the owner's money that the shop sends back with the vehicle, if any. */
    public record ReceiveReq(@NotEmpty List<@Valid ReceiveLine> items, @Size(max = 300) String remarks,
                             @DecimalMin("0.01") @Digits(integer = 8, fraction = 2) BigDecimal cash) {}

    public record ResolveLine(@NotNull Long itemId, @NotBlank @Pattern(regexp = "TRANSIT_LOSS|RETURNED_TO_FARM") String resolution) {}

    public record Item(long id, long batchId, String batchCode, long productId, String productName, LocalDate bestBeforeDate,
                       int dispatchedQty, Integer receivedQty, Integer damagedQty, Integer shortQty, String discrepancyResolution, BaseUnit baseUnit) {}

    public record Dispatch(long id, String dispatchNo, long retailerId, String shopName, String status, LocalDateTime dispatchedAt,
                           LocalDateTime receivedAt, String vehicleOrNote, String remarks, LocalDateTime createdAt, List<Item> items,
                           ShopCashService.Handover cash) {}

    record Head(long id, String dispatchNo, long retailerId, String shopName, String status, LocalDateTime dispatchedAt,
                LocalDateTime receivedAt, String vehicleOrNote, String remarks, LocalDateTime createdAt) {}

    @Transactional
    public Dispatch create(CreateReq r, long userId) {
        String rs = db.sql("SELECT status FROM retailers WHERE id = ?").param(r.retailerId()).query(String.class)
                .optional().orElseThrow(() -> ApiException.notFound("Retailer"));
        if (!"ACTIVE".equals(rs)) throw ApiException.unprocessable("RETAILER_INACTIVE", "Retailer is inactive");
        boolean draft = Boolean.TRUE.equals(r.draft());

        var kh = new GeneratedKeyHolder();
        db.sql("INSERT INTO stock_dispatches (dispatch_no, retailer_id, status, vehicle_or_note, remarks) VALUES (CONCAT('TMP-', UUID_SHORT()),?,?,?,?)")
                .params(r.retailerId(), "DRAFT", r.vehicleOrNote(), r.remarks()).update(kh);
        long id = kh.getKey().longValue();
        String no = "DSP-" + LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE) + "-" + String.format("%05d", id);
        db.sql("UPDATE stock_dispatches SET dispatch_no = ? WHERE id = ?").params(no, id).update();

        // resolve lines into concrete batches (FEFO unless a batch is given)
        Map<Long, Integer> perBatch = new LinkedHashMap<>();
        for (Line l : r.lines()) {
            if (l.batchId() != null) {
                perBatch.merge(l.batchId(), l.qty(), Integer::sum);
            } else if (l.productId() != null) {
                int left = l.qty();
                for (InventoryService.FarmRow f : inv.lockFarmFefo(l.productId())) {
                    int already = perBatch.getOrDefault(f.batchId(), 0);
                    int take = Math.min(left, f.onHandQty() - f.blockedQty() - already);
                    if (take <= 0) continue;
                    perBatch.merge(f.batchId(), take, Integer::sum);
                    left -= take;
                    if (left == 0) break;
                }
                if (left > 0) throw inv.insufficient("farm", l.productId(), l.qty(), l.qty() - left);
            } else {
                throw ApiException.badRequest("Each line needs productId or batchId");
            }
        }
        for (var e : perBatch.entrySet()) {
            long pid = db.sql("SELECT product_id FROM egg_batches WHERE id = ?").param(e.getKey()).query(Long.class)
                    .optional().orElseThrow(() -> ApiException.notFound("Batch"));
            db.sql("INSERT INTO stock_dispatch_items (dispatch_id, batch_id, product_id, dispatched_qty) VALUES (?,?,?,?)")
                    .params(id, e.getKey(), pid, e.getValue()).update();
        }
        if (r.requestId() != null) requests.attachDispatch(r.requestId(), r.retailerId(), id);
        if (!draft) send(id, userId);
        return get(id);
    }

    @Transactional
    public Dispatch dispatchDraft(long id, long userId) {
        Head h = head(id, true);
        if (!"DRAFT".equals(h.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Only drafts can be dispatched");
        send(id, userId);
        return get(id);
    }

    private void send(long id, long userId) {
        Head h = head(id, true);
        List<Item> items = items(id);
        for (Item i : items.stream().sorted(Comparator.comparingLong(Item::batchId)).toList()) {
            inv.farmDispatchOut(i.batchId(), i.dispatchedQty(), Ref.of("DISPATCH", id), userId);
        }
        db.sql("UPDATE stock_dispatches SET status = 'DISPATCHED', dispatched_at = NOW(3), dispatched_by = ? WHERE id = ?")
                .params(userId, id).update();
        Map<Long, String> sent = new LinkedHashMap<>(); // one line per item, whatever its batches
        items.stream().collect(Collectors.groupingBy(Item::productId, LinkedHashMap::new, Collectors.toList())).forEach((p, l) ->
                sent.put(p, l.getFirst().productName() + " " + l.getFirst().baseUnit().text(l.stream().mapToInt(Item::dispatchedQty).sum())));
        notify.toRetailer(h.retailerId(), "DISPATCH_CREATED", "Stock on the way",
                String.join(", ", sent.values()) + " sent to your shop (" + h.dispatchNo() + "). Please confirm on arrival.", "DISPATCH", id);
    }

    @Transactional
    public Dispatch cancel(long id, long userId) {
        Head h = head(id, true);
        if ("DISPATCHED".equals(h.status())) {
            for (Item i : items(id).stream().sorted(Comparator.comparingLong(Item::batchId)).toList()) {
                inv.farmDispatchCancel(i.batchId(), i.dispatchedQty(), Ref.of("DISPATCH", id), userId);
            }
            notify.toRetailer(h.retailerId(), "DISPATCH_CANCELLED", "Dispatch cancelled", h.dispatchNo() + " was cancelled by the farm.", "DISPATCH", id);
        } else if (!"DRAFT".equals(h.status())) {
            throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Received dispatches cannot be cancelled; use a stock adjustment");
        }
        db.sql("UPDATE stock_dispatches SET status = 'CANCELLED' WHERE id = ?").param(id).update();
        return get(id);
    }

    /** Retailer confirms the eggs that arrived (FR-013). received + damaged + short must equal dispatched. */
    @Transactional
    public Dispatch receive(long id, long retailerId, ReceiveReq r, long userId) {
        Head h = head(id, true);
        if (h.retailerId() != retailerId) throw ApiException.notFound("Dispatch");
        if (!"DISPATCHED".equals(h.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Dispatch is not awaiting receipt");
        Map<Long, Item> items = new HashMap<>();
        items(id).forEach(i -> items.put(i.id(), i));
        Map<Long, ReceiveLine> lines = new HashMap<>();
        for (ReceiveLine l : r.items()) {
            if (!items.containsKey(l.itemId())) throw ApiException.badRequest("Unknown item " + l.itemId());
            lines.put(l.itemId(), l);
        }
        if (lines.size() != items.size()) throw ApiException.badRequest("Every dispatched item must be confirmed");
        boolean partial = false;
        for (Item i : items.values().stream().sorted(Comparator.comparingLong(Item::batchId)).toList()) {
            ReceiveLine l = lines.get(i.id());
            int dmg = Optional.ofNullable(l.damagedQty()).orElse(0), sht = Optional.ofNullable(l.shortQty()).orElse(0);
            if (l.receivedQty() + dmg + sht != i.dispatchedQty())
                throw ApiException.badRequest("Item " + i.id() + ": received + damaged + short must equal " + i.dispatchedQty());
            partial |= dmg + sht > 0;
            inv.receive(retailerId, i.batchId(), i.dispatchedQty(), l.receivedQty(), dmg + sht, Ref.of("DISPATCH", id), userId);
            db.sql("UPDATE stock_dispatch_items SET received_qty = ?, damaged_qty = ?, short_qty = ? WHERE id = ?")
                    .params(l.receivedQty(), dmg, sht, i.id()).update();
        }
        String status = partial ? "PARTIALLY_RECEIVED" : "RECEIVED";
        db.sql("UPDATE stock_dispatches SET status = ?, received_at = NOW(3), received_by = ?, remarks = COALESCE(?, remarks) WHERE id = ?")
                .params(status, userId, r.remarks(), id).update();
        if (r.cash() != null) cash.giveWithVehicle(retailerId, id, r.cash(), userId);
        if (partial) {
            notify.toOwners("DISPATCH_DISCREPANCY", "Stock shortage reported",
                    h.shopName() + " reported damaged/short stock on " + h.dispatchNo() + ". Please reconcile.", "DISPATCH", id);
        }
        return get(id);
    }

    /** Owner records how each short/damaged quantity is settled (FR-039). Stock already left the farm as TRANSIT_LOSS. */
    @Transactional
    public Dispatch resolve(long id, List<@Valid ResolveLine> lines, long userId) {
        Head h = head(id, true);
        if (!"PARTIALLY_RECEIVED".equals(h.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Nothing to reconcile");
        for (ResolveLine l : lines) {
            int n = db.sql("UPDATE stock_dispatch_items SET discrepancy_resolution = ? WHERE id = ? AND dispatch_id = ?")
                    .params(l.resolution(), l.itemId(), id).update();
            if (n == 0) throw ApiException.badRequest("Unknown item " + l.itemId());
        }
        int open = db.sql("""
                SELECT COUNT(*) FROM stock_dispatch_items WHERE dispatch_id = ?
                AND (COALESCE(damaged_qty,0) + COALESCE(short_qty,0)) > 0 AND discrepancy_resolution IS NULL""")
                .param(id).query(Integer.class).single();
        if (open == 0) db.sql("UPDATE stock_dispatches SET status = 'CLOSED' WHERE id = ?").param(id).update();
        return get(id);
    }

    // ------------------------------------------------------------------ queries
    static final String HEAD = """
            SELECT d.id, d.dispatch_no, d.retailer_id, r.shop_name, d.status, d.dispatched_at, d.received_at,
                   d.vehicle_or_note, d.remarks, d.created_at
            FROM stock_dispatches d JOIN retailers r ON r.id = d.retailer_id""";

    private Head head(long id, boolean lock) {
        return db.sql(HEAD + " WHERE d.id = ?" + (lock ? " FOR UPDATE" : "")).param(id).query(Head.class).optional()
                .orElseThrow(() -> ApiException.notFound("Dispatch"));
    }

    private List<Item> items(long id) {
        return db.sql("""
                SELECT i.id, i.batch_id, b.batch_code, i.product_id, p.name AS product_name, b.best_before_date, i.dispatched_qty,
                       i.received_qty, i.damaged_qty, i.short_qty, i.discrepancy_resolution, p.base_unit
                FROM stock_dispatch_items i JOIN egg_batches b ON b.id = i.batch_id JOIN products p ON p.id = i.product_id
                WHERE i.dispatch_id = ? ORDER BY i.id""").param(id).query(Item.class).list();
    }

    public Dispatch get(long id) {
        Head h = head(id, false);
        return new Dispatch(h.id(), h.dispatchNo(), h.retailerId(), h.shopName(), h.status(), h.dispatchedAt(), h.receivedAt(),
                h.vehicleOrNote(), h.remarks(), h.createdAt(), items(id), cash.ofDispatch(id));
    }

    public Dispatch getForRetailer(long id, long retailerId) {
        Dispatch d = get(id);
        if (d.retailerId() != retailerId) throw ApiException.notFound("Dispatch");
        return d;
    }

    public List<Dispatch> list(Long retailerId, String status, int limit, int offset) {
        return db.sql(HEAD + " WHERE (:r IS NULL OR d.retailer_id = :r) AND (:s IS NULL OR d.status = :s) ORDER BY d.id DESC LIMIT :l OFFSET :o")
                .param("r", retailerId).param("s", status).param("l", limit).param("o", offset)
                .query(Head.class).list().stream()
                .map(h -> new Dispatch(h.id(), h.dispatchNo(), h.retailerId(), h.shopName(), h.status(), h.dispatchedAt(),
                        h.receivedAt(), h.vehicleOrNote(), h.remarks(), h.createdAt(), items(h.id()), null))
                .toList();
    }
}
