package com.edids.complaint;

import com.edids.catalog.BaseUnit;
import com.edids.cash.ShopLedger;
import com.edids.cash.ShopLedger.Account;
import com.edids.common.ApiException;
import com.edids.inventory.InventoryService;
import com.edids.inventory.InventoryService.Ref;
import com.edids.notification.NotificationService;
import com.edids.order.OrderStatus;
import com.edids.photo.PhotoService;
import com.edids.security.AuthUser;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDateTime;
import java.util.List;

/**
 * App support: a customer reports an egg problem with a photo, at most {@link #HOURS} hours after delivery. The shop may
 * reply and the owner decides. The shop then hands over the new eggs or the money and marks it as given.
 */
@Service
public class ComplaintService {
    public static final int HOURS = 2;
    private static final String REF = "COMPLAINT";
    private final JdbcClient db;
    private final NotificationService notify;
    private final PhotoService photos;
    private final InventoryService inv;

    private final ShopLedger ledger;

    public ComplaintService(JdbcClient db, NotificationService notify, PhotoService photos, InventoryService inv, ShopLedger ledger) {
        this.db = db; this.notify = notify; this.photos = photos; this.inv = inv; this.ledger = ledger;
    }

    public record CreateReq(@NotNull Long productId, @NotBlank @Pattern(regexp = "BROKEN|BAD|SHORT|OTHER") String problem,
                            @NotNull @Positive Integer eggQty, @NotBlank @Size(max = 500) String description) {}

    public record ReplyReq(@NotBlank @Size(max = 300) String text) {}

    /** A rejection needs a note, which the customer reads as the reason. */
    public record DecideReq(@NotBlank @Pattern(regexp = "NEW_EGGS|MONEY_BACK|REJECT") String decision, @Size(max = 300) String note) {}

    /** {@code customerOrders} and {@code customerComplaints} are only for the owner. */
    public record Complaint(long id, String complaintNo, long orderId, String orderNo, LocalDateTime deliveredAt, String paymentMethod,
                            long customerId, String customerName, long retailerId, String shopName, long productId, String productName,
                            String problem, int eggQty, String description, String status, String decision, BigDecimal refundAmount,
                            String ownerNote, String shopReply, LocalDateTime decidedAt, LocalDateTime settledAt, LocalDateTime createdAt,
                            Long deliveryPhotoId, Long photoId, Integer customerOrders, Integer customerComplaints, BaseUnit baseUnit) {
        String qty() { return baseUnit.text(eggQty); }

        Complaint withoutCounts() {
            return new Complaint(id, complaintNo, orderId, orderNo, deliveredAt, paymentMethod, customerId, customerName, retailerId, shopName,
                    productId, productName, problem, eggQty, description, status, decision, refundAmount, ownerNote, shopReply, decidedAt,
                    settledAt, createdAt, deliveryPhotoId, photoId, null, null, baseUnit);
        }
    }

    // ------------------------------------------------------------------ customer
    @Transactional
    public void photo(long orderId, byte[] photo, long customerId) {
        reportable(orderId, customerId);
        photos.save(orderId, PhotoService.Kind.COMPLAINT, photo, customerId);
    }

    @Transactional
    public Complaint create(long orderId, CreateReq r, long customerId) {
        O o = reportable(orderId, customerId);
        if (photos.find(orderId, PhotoService.Kind.COMPLAINT).isEmpty())
            throw ApiException.unprocessable("PHOTO_REQUIRED", "Please add a photo of the problem");
        record Bought(int eggs, BigDecimal paid) {}
        Bought b = db.sql("SELECT COALESCE(SUM(egg_qty), 0) AS eggs, COALESCE(SUM(line_total), 0) AS paid FROM order_items WHERE order_id = ? AND product_id = ?")
                .params(orderId, r.productId()).query(Bought.class).single();
        if (b.eggs() == 0) throw ApiException.badRequest("This variety is not in the order");
        if (r.eggQty() > b.eggs()) throw ApiException.badRequest("The order has only " + inv.qtyText(r.productId(), b.eggs()) + " of this item");
        BigDecimal refund = b.paid().multiply(BigDecimal.valueOf(r.eggQty())).divide(BigDecimal.valueOf(b.eggs()), 2, RoundingMode.HALF_UP);
        var kh = new GeneratedKeyHolder();
        db.sql("""
                INSERT INTO complaints (order_id, customer_id, retailer_id, product_id, problem, egg_qty, description, refund_amount)
                VALUES (?,?,?,?,?,?,?,?)""")
                .params(orderId, customerId, o.retailerId(), r.productId(), r.problem(), r.eggQty(), r.description().trim(), refund).update(kh);
        Complaint c = get(kh.getKey().longValue());
        String text = c.orderNo() + " · " + c.shopName() + " · " + c.qty() + ": " + c.description();
        notify.toOwners("COMPLAINT", "New complaint " + c.complaintNo(), text, REF, c.id());
        notify.toRetailer(c.retailerId(), "COMPLAINT", "Customer complaint " + c.complaintNo(), text, REF, c.id());
        return c.withoutCounts();
    }

    record O(long customerId, long retailerId, String status, boolean inTime, boolean reported) {}

    private O reportable(long orderId, long customerId) {
        O o = db.sql("""
                SELECT o.customer_id, o.retailer_id, o.status, COALESCE(o.delivered_at > NOW(3) - INTERVAL ? HOUR, FALSE) AS in_time,
                       EXISTS (SELECT 1 FROM complaints c WHERE c.order_id = o.id) AS reported
                FROM orders o WHERE o.id = ? FOR UPDATE""").params(HOURS, orderId).query(O.class)
                .optional().filter(x -> x.customerId() == customerId).orElseThrow(() -> ApiException.notFound("Order"));
        if (!OrderStatus.DELIVERED.equals(o.status())) throw ApiException.conflict("NOT_DELIVERED", "Support opens after delivery");
        if (o.reported()) throw ApiException.conflict("ALREADY_REPORTED", "You have already sent a complaint for this order");
        if (!o.inTime()) throw ApiException.conflict("SUPPORT_CLOSED", "Support is open for " + HOURS + " hours after delivery");
        return o;
    }

    // ------------------------------------------------------------------ shop
    @Transactional
    public Complaint reply(long id, String text, AuthUser u) {
        Complaint c = lock(id, u.requireRetailer());
        requireOpen(c);
        db.sql("UPDATE complaints SET shop_reply = ? WHERE id = ?").params(text.trim(), id).update();
        notify.toOwners("COMPLAINT_REPLY", c.shopName() + " replied", c.complaintNo() + ": " + text.trim(), REF, id);
        return getForRetailer(id, u.requireRetailer());
    }

    /** The shop has handed over what the owner decided. New eggs leave the shop's stock now. */
    @Transactional
    public Complaint settle(long id, AuthUser u) {
        Complaint c = lock(id, u.requireRetailer());
        if (!"SOLVED".equals(c.status()) || c.settledAt() != null)
            throw ApiException.conflict("INVALID_STATUS_TRANSITION", "There is nothing to hand over for this complaint");
        boolean eggs = "NEW_EGGS".equals(c.decision());
        if (eggs) inv.giveReplacement(c.retailerId(), c.productId(), c.eggQty(), Ref.of("ORDER", c.orderId()), "Replacement " + c.complaintNo(), u.id());
        else ledger.add(Account.CASH, c.retailerId(), "REFUND", c.refundAmount().negate(), id, c.complaintNo());
        db.sql("UPDATE complaints SET settled_at = NOW(3), settled_by = ? WHERE id = ?").params(u.id(), id).update();
        notify.toUser(c.customerId(), "COMPLAINT_SETTLED", eggs ? "Replacement given" : "Money returned",
                c.complaintNo() + ": the shop says you got " + (eggs ? c.qty() + " new" : "₹" + c.refundAmount()), REF, id);
        return getForRetailer(id, u.requireRetailer());
    }

    // ------------------------------------------------------------------ owner
    @Transactional
    public Complaint decide(long id, DecideReq r, long userId) {
        Complaint c = lock(id, null);
        requireOpen(c);
        boolean reject = "REJECT".equals(r.decision());
        String note = r.note() == null || r.note().isBlank() ? null : r.note().trim();
        if (reject && note == null) throw ApiException.badRequest("Write the reason for the customer");
        db.sql("UPDATE complaints SET status = ?, decision = ?, owner_note = ?, decided_by = ?, decided_at = NOW(3) WHERE id = ?")
                .params(reject ? "REJECTED" : "SOLVED", reject ? null : r.decision(), note, userId, id).update();
        String result = switch (r.decision()) {
            case "NEW_EGGS" -> c.qty() + " new";
            case "MONEY_BACK" -> "₹" + c.refundAmount() + " back";
            default -> "Not accepted";
        };
        String text = c.complaintNo() + ": " + result + (note == null ? "" : ". " + note);
        notify.toUser(c.customerId(), "COMPLAINT_DECIDED", reject ? "Complaint not accepted" : "Complaint solved", text, REF, id);
        notify.toRetailer(c.retailerId(), "COMPLAINT_DECIDED", reject ? "Complaint rejected by the owner" : "Give this to the customer", text, REF, id);
        return get(id);
    }

    private static void requireOpen(Complaint c) {
        if (!"OPEN".equals(c.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "The owner has already decided");
    }

    // ------------------------------------------------------------------ queries
    private static final String VIEW = """
            SELECT c.id, CONCAT('C-', c.id) AS complaint_no, c.order_id, o.order_no, o.delivered_at, o.payment_method, c.customer_id,
                   u.full_name AS customer_name, c.retailer_id, r.shop_name, c.product_id, p.name AS product_name, c.problem, c.egg_qty,
                   c.description, c.status, c.decision, c.refund_amount, c.owner_note, c.shop_reply, c.decided_at, c.settled_at, c.created_at,
                   (SELECT h.id FROM photos h WHERE h.order_id = c.order_id AND h.kind = 'DELIVERY') AS delivery_photo_id,
                   (SELECT h.id FROM photos h WHERE h.order_id = c.order_id AND h.kind = 'COMPLAINT') AS photo_id,
                   (SELECT COUNT(*) FROM orders x WHERE x.customer_id = c.customer_id AND x.status = 'DELIVERED') AS customer_orders,
                   (SELECT COUNT(*) FROM complaints x WHERE x.customer_id = c.customer_id) AS customer_complaints, p.base_unit
            FROM complaints c JOIN orders o ON o.id = c.order_id JOIN users u ON u.id = c.customer_id
            JOIN retailers r ON r.id = c.retailer_id JOIN products p ON p.id = c.product_id
            """;

    private Complaint lock(long id, Long retailerId) {
        db.sql("SELECT id FROM complaints WHERE id = ? FOR UPDATE").param(id).query(Long.class).optional();
        Complaint c = get(id);
        if (retailerId != null && c.retailerId() != retailerId) throw ApiException.notFound("Complaint");
        return c;
    }

    public Complaint get(long id) {
        return db.sql(VIEW + "WHERE c.id = ?").param(id).query(Complaint.class).optional().orElseThrow(() -> ApiException.notFound("Complaint"));
    }

    public Complaint getForRetailer(long id, long retailerId) {
        Complaint c = get(id);
        if (c.retailerId() != retailerId) throw ApiException.notFound("Complaint");
        return c.withoutCounts();
    }

    /** Newest first; for the owner and the shop, complaints that need something from them come first. */
    /** NEW waits for the owner, WORKING for the shop, DONE for nobody. */
    public enum Stage { NEW, WORKING, DONE }

    private static final String STAGE = "CASE WHEN c.status = 'OPEN' THEN 'NEW' WHEN c.status = 'SOLVED' AND c.settled_at IS NULL THEN 'WORKING' ELSE 'DONE' END";

    public record Count(String name, int count) {}

    /** All problems by stage, and those of the last 30 days by kind and by shop, most first. */
    public record Summary(List<Count> stages, List<Count> problems, List<Count> shops) {}

    public Summary summary(Long retailerId) {
        String recent = " AND c.created_at > NOW(3) - INTERVAL 30 DAY";
        return new Summary(counts(STAGE, "", retailerId), counts("c.problem", recent, retailerId), counts("r.shop_name", recent, retailerId));
    }

    private List<Count> counts(String what, String where, Long retailerId) {
        return db.sql("SELECT " + what + " AS name, COUNT(*) AS count FROM complaints c JOIN retailers r ON r.id = c.retailer_id"
                + " WHERE (:r IS NULL OR c.retailer_id = :r)" + where + " GROUP BY name ORDER BY count DESC, name").param("r", retailerId).query(Count.class).list();
    }

    public List<Complaint> list(Long customerId, Long retailerId, String status, Stage stage, int limit, int offset) {
        List<Complaint> l = db.sql(VIEW + """
                WHERE (:c IS NULL OR c.customer_id = :c) AND (:r IS NULL OR c.retailer_id = :r) AND (:s IS NULL OR c.status = :s)
                  AND (:g IS NULL OR %s = :g)
                ORDER BY (:c IS NULL AND (c.status = 'OPEN' OR (:r IS NOT NULL AND c.status = 'SOLVED' AND c.settled_at IS NULL))) DESC, c.id DESC
                LIMIT :l OFFSET :o""".formatted(STAGE))
                .param("g", stage == null ? null : stage.name()).param("c", customerId).param("r", retailerId).param("s", status).param("l", limit).param("o", offset).query(Complaint.class).list();
        return customerId == null && retailerId == null ? l : l.stream().map(Complaint::withoutCounts).toList();
    }
}
