package com.edids.request;

import com.edids.catalog.BaseUnit;
import com.edids.common.ApiException;
import com.edids.notification.NotificationService;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.util.*;
import java.util.stream.Collectors;

/**
 * A shop asks the farm for eggs. The owner accepts, changes the quantity or rejects. A request never moves stock:
 * the accepted eggs leave the farm as a dispatch, and from then on the request shows the status of that dispatch.
 */
@Service
public class BatchRequestService {
    private static final ZoneId ZONE = ZoneId.of("Asia/Kolkata");
    private static final String REF = "BATCH_REQUEST";
    private final JdbcClient db;
    private final NotificationService notify;

    public BatchRequestService(JdbcClient db, NotificationService notify) { this.db = db; this.notify = notify; }

    /** Units are trays, packs or pieces, as the variety is sold. */
    public record ItemReq(@NotNull Long productId, @NotNull @PositiveOrZero @Max(10_000) Integer units) {}

    public record CreateReq(@NotNull LocalDate neededBy, @Size(max = 300) String remarks,
                            @NotEmpty @Size(max = 50) List<@Valid ItemReq> items) {}

    /** Items left out keep the quantity the shop asked for. */
    public record AcceptReq(@Size(max = 50) List<@Valid ItemReq> items, @Size(max = 300) String note) {}

    public record RejectReq(@NotBlank @Size(max = 300) String reason) {}

    public record Item(long productId, String productName, String productNameHi, String saleUnit, int unitSize,
                       int requestedUnits, Integer acceptedUnits, int farmAvailableUnits, BaseUnit baseUnit) {}

    public record Event(String status, String changedByRole, String note, LocalDateTime changedAt) {}

    public record Request(long id, String requestNo, long retailerId, String shopName, String status, LocalDate neededBy, String remarks,
                          String ownerNote, Long dispatchId, String dispatchNo, LocalDateTime createdAt, List<Item> items, List<Event> history) {}

    // ------------------------------------------------------------------ shop
    @Transactional
    public Request create(CreateReq r, AuthUser u) {
        long rid = u.requireRetailer();
        if (r.neededBy().isBefore(LocalDate.now(ZONE))) throw ApiException.badRequest("Choose today or a later date");
        Map<Long, Integer> units = units(r.items());
        units.values().removeIf(q -> q == 0);
        if (units.isEmpty()) throw ApiException.badRequest("Enter how much you need");
        var kh = new GeneratedKeyHolder();
        db.sql("INSERT INTO batch_requests (request_no, retailer_id, needed_by, remarks, created_by) VALUES (CONCAT('TMP-', UUID_SHORT()),?,?,?,?)")
                .params(rid, r.neededBy(), blankToNull(r.remarks()), u.id()).update(kh);
        long id = kh.getKey().longValue();
        db.sql("UPDATE batch_requests SET request_no = ? WHERE id = ?").params("REQ-" + String.format("%05d", id), id).update();
        for (var e : units.entrySet()) {
            int n = db.sql("""
                    INSERT INTO batch_request_items (request_id, product_id, unit_size, requested_qty)
                    SELECT ?, id, unit_size, unit_size * ? FROM products WHERE id = ? AND status = 'ACTIVE'""")
                    .params(id, e.getValue(), e.getKey()).update();
            if (n == 0) throw ApiException.notFound("Variety " + e.getKey());
        }
        history(id, "PENDING", u, blankToNull(r.remarks()));
        Request q = get(id);
        notify.toOwners("BATCH_REQUEST", "Stock needed: " + q.shopName(),
                q.requestNo() + ": " + summary(q, false) + ". Needed by " + q.neededBy(), REF, id);
        return q;
    }

    /** The shop takes back a request the owner has not answered yet. */
    @Transactional
    public Request withdraw(long id, AuthUser u) {
        Head h = pending(id, u.requireRetailer());
        setStatus(id, "WITHDRAWN", null, u);
        notify.toOwners("BATCH_REQUEST_WITHDRAWN", "Egg request taken back", h.shopName() + " took back " + h.requestNo(), REF, id);
        return get(id);
    }

    // ------------------------------------------------------------------ owner
    @Transactional
    public Request accept(long id, AcceptReq r, AuthUser u) {
        Head h = pending(id, null);
        db.sql("UPDATE batch_request_items SET accepted_qty = requested_qty WHERE request_id = ?").param(id).update();
        if (r.items() != null) {
            for (var e : units(r.items()).entrySet()) {
                boolean known = db.sql("SELECT COUNT(*) FROM batch_request_items WHERE request_id = ? AND product_id = ?")
                        .params(id, e.getKey()).query(Integer.class).single() > 0;
                if (!known) throw ApiException.badRequest("The shop did not ask for variety " + e.getKey());
                db.sql("UPDATE batch_request_items SET accepted_qty = unit_size * ? WHERE request_id = ? AND product_id = ?")
                        .params(e.getValue(), id, e.getKey()).update();
            }
        }
        int total = db.sql("SELECT SUM(accepted_qty) FROM batch_request_items WHERE request_id = ?").param(id).query(Integer.class).single();
        if (total == 0) throw ApiException.badRequest("All quantities are zero. Reject the request instead.");
        setStatus(id, "ACCEPTED", blankToNull(r.note()), u);
        Request q = get(id);
        boolean changed = q.items().stream().anyMatch(i -> i.requestedUnits() != i.acceptedUnits());
        notify.toRetailer(h.retailerId(), "BATCH_REQUEST_ACCEPTED", changed ? "Egg request accepted with changes" : "Egg request accepted",
                q.requestNo() + ": " + summary(q, true) + (q.ownerNote() == null ? "" : ". " + q.ownerNote()), REF, id);
        return q;
    }

    @Transactional
    public Request reject(long id, String reason, AuthUser u) {
        Head h = pending(id, null);
        setStatus(id, "REJECTED", reason.trim(), u);
        notify.toRetailer(h.retailerId(), "BATCH_REQUEST_REJECTED", "Egg request rejected", h.requestNo() + ": " + reason.trim(), REF, id);
        return get(id);
    }

    /** Called while the dispatch for a request is created, in the same transaction. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void attachDispatch(long id, long retailerId, long dispatchId) {
        Head h = lock(id);
        if (h.retailerId() != retailerId) throw ApiException.badRequest("This request is from another shop");
        if (!"ACCEPTED".equals(h.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Accept the request first");
        if (h.dispatchId() != null) {
            String s = db.sql("SELECT status FROM stock_dispatches WHERE id = ?").param(h.dispatchId()).query(String.class).single();
            if (!"CANCELLED".equals(s)) throw ApiException.conflict("ALREADY_DISPATCHED", "Eggs for this request were already sent");
        }
        db.sql("UPDATE batch_requests SET dispatch_id = ? WHERE id = ?").params(dispatchId, id).update();
    }

    // ------------------------------------------------------------------ queries
    /** An accepted request follows its dispatch; a cancelled dispatch makes it "accepted" again. */
    private static final String STATUS = """
            CASE WHEN q.status = 'ACCEPTED' AND d.status = 'DISPATCHED' THEN 'DISPATCHED'
                 WHEN q.status = 'ACCEPTED' AND d.status IN ('RECEIVED','PARTIALLY_RECEIVED','CLOSED') THEN 'RECEIVED'
                 ELSE q.status END""";

    record Head(long id, String requestNo, long retailerId, String shopName, String status, LocalDate neededBy, String remarks,
                String ownerNote, Long dispatchId, LocalDateTime createdAt) {}

    record View(long id, String requestNo, long retailerId, String shopName, String status, LocalDate neededBy, String remarks,
                String ownerNote, Long dispatchId, String dispatchNo, LocalDateTime createdAt, LocalDateTime dispatchedAt, LocalDateTime receivedAt) {}

    private static final String VIEW = """
            SELECT q.id, q.request_no, q.retailer_id, r.shop_name, %s AS status, q.needed_by, q.remarks, q.owner_note,
                   IF(d.status = 'CANCELLED', NULL, d.id) AS dispatch_id, IF(d.status = 'CANCELLED', NULL, d.dispatch_no) AS dispatch_no,
                   q.created_at, IF(d.status = 'CANCELLED', NULL, d.dispatched_at) AS dispatched_at, d.received_at
            FROM batch_requests q JOIN retailers r ON r.id = q.retailer_id LEFT JOIN stock_dispatches d ON d.id = q.dispatch_id
            """.formatted(STATUS);

    public Request get(long id) {
        return db.sql(VIEW + " WHERE q.id = ?").param(id).query(View.class).optional().map(this::full)
                .orElseThrow(() -> ApiException.notFound("Request"));
    }

    public Request getForRetailer(long id, long retailerId) {
        Request r = get(id);
        if (r.retailerId() != retailerId) throw ApiException.notFound("Request");
        return r;
    }

    public List<Request> list(Long retailerId, String status, int limit, int offset) {
        return db.sql(VIEW + " WHERE (:r IS NULL OR q.retailer_id = :r) AND (:s IS NULL OR " + STATUS + " = :s) ORDER BY q.id DESC LIMIT :l OFFSET :o")
                .param("r", retailerId).param("s", status).param("l", limit).param("o", offset)
                .query(View.class).list().stream().map(this::full).toList();
    }

    private Request full(View v) {
        List<Item> items = db.sql("""
                SELECT i.product_id, p.name AS product_name, p.name_hi AS product_name_hi, p.sale_unit, i.unit_size,
                       i.requested_qty DIV i.unit_size AS requested_units, i.accepted_qty DIV i.unit_size AS accepted_units,
                       COALESCE((SELECT SUM(f.on_hand_qty - f.blocked_qty) FROM farm_inventory f JOIN egg_batches b ON b.id = f.batch_id
                                 WHERE f.product_id = i.product_id AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE()), 0)
                           DIV i.unit_size AS farm_available_units, p.base_unit
                FROM batch_request_items i JOIN products p ON p.id = i.product_id WHERE i.request_id = ? ORDER BY i.id""")
                .param(v.id()).query(Item.class).list();
        List<Event> events = new ArrayList<>(db.sql("""
                SELECT status, changed_by_role, note, changed_at FROM batch_request_history WHERE request_id = ? ORDER BY id""")
                .param(v.id()).query(Event.class).list());
        if (v.dispatchedAt() != null) events.add(new Event("DISPATCHED", "OWNER", v.dispatchNo(), v.dispatchedAt()));
        if (v.receivedAt() != null) events.add(new Event("RECEIVED", "RETAILER", null, v.receivedAt()));
        return new Request(v.id(), v.requestNo(), v.retailerId(), v.shopName(), v.status(), v.neededBy(), v.remarks(), v.ownerNote(),
                v.dispatchId(), v.dispatchNo(), v.createdAt(), items, events);
    }

    // ------------------------------------------------------------------ helpers
    private Head lock(long id) {
        return db.sql("""
                SELECT q.id, q.request_no, q.retailer_id, r.shop_name, q.status, q.needed_by, q.remarks, q.owner_note, q.dispatch_id, q.created_at
                FROM batch_requests q JOIN retailers r ON r.id = q.retailer_id WHERE q.id = ? FOR UPDATE OF q""")
                .param(id).query(Head.class).optional().orElseThrow(() -> ApiException.notFound("Request"));
    }

    private Head pending(long id, Long retailerId) {
        Head h = lock(id);
        if (retailerId != null && h.retailerId() != retailerId) throw ApiException.notFound("Request");
        if (!"PENDING".equals(h.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "This request was already answered");
        return h;
    }

    private void setStatus(long id, String status, String note, AuthUser u) {
        db.sql("UPDATE batch_requests SET status = ?, owner_note = ? WHERE id = ?").params(status, note, id).update();
        history(id, status, u, note);
    }

    private void history(long id, String status, AuthUser u, String note) {
        db.sql("INSERT INTO batch_request_history (request_id, status, changed_by, changed_by_role, note) VALUES (?,?,?,?,?)")
                .params(id, status, u.id(), u.role(), note).update();
    }

    private static Map<Long, Integer> units(List<ItemReq> items) {
        Map<Long, Integer> m = new LinkedHashMap<>();
        for (ItemReq i : items) m.merge(i.productId(), i.units(), Integer::sum);
        return m;
    }

    private static String summary(Request q, boolean accepted) {
        return q.items().stream()
                .map(i -> i.productName() + " " + i.baseUnit().text((accepted ? i.acceptedUnits() : i.requestedUnits()) * i.unitSize()))
                .collect(Collectors.joining(", "));
    }

    private static String blankToNull(String s) { return s == null || s.isBlank() ? null : s.trim(); }
}
