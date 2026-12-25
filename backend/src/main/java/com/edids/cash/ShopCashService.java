package com.edids.cash;

import com.edids.cash.ShopLedger.Account;
import com.edids.common.ApiException;
import com.edids.notification.NotificationService;
import com.edids.photo.PhotoService;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

/**
 * The owner's cash that is with the shops. Sales add to it by themselves. It goes down when the owner confirms the money the shop
 * gave, by hand, by UPI or with the vehicle that brought the stock.
 */
@Service
public class ShopCashService {
    private static final String REF = "SHOP_CASH";
    private final JdbcClient db;
    private final ShopLedger ledger;
    private final NotificationService notify;
    private final PhotoService photos;

    public ShopCashService(JdbcClient db, ShopLedger ledger, NotificationService notify, PhotoService photos) {
        this.db = db; this.ledger = ledger; this.notify = notify; this.photos = photos;
    }

    public record GiveReq(@NotNull @DecimalMin("0.01") @Digits(integer = 8, fraction = 2) BigDecimal amount,
                          @NotBlank @Pattern(regexp = "CASH|UPI") String mode, @Size(max = 60) String reference) {}

    /** Without an amount all of it has arrived; a smaller amount leaves the rest with the shop. */
    public record DecideReq(@NotNull Boolean received, @DecimalMin("0.01") @Digits(integer = 8, fraction = 2) BigDecimal amount,
                            @Size(max = 200) String note) {}

    public record Handover(long id, long retailerId, String shopName, Long dispatchId, String dispatchNo, BigDecimal amount, BigDecimal receivedAmount,
                           String mode, String reference, boolean hasPhoto, String status, String ownerNote, boolean byOwner,
                           LocalDateTime createdAt, LocalDateTime decidedAt) {}

    /** {@code onTheWay} is given but not confirmed; it is still part of the balance. */
    public record Shop(long retailerId, String shopName, BigDecimal balance, BigDecimal onTheWay, LocalDateTime lastAt, BigDecimal lastAmount) {}

    public record Overview(BigDecimal total, List<Shop> shops, List<Handover> waiting) {}

    // ------------------------------------------------------------------ shop
    @Transactional
    public Handover give(long retailerId, String key, GiveReq r, long userId) {
        Optional<Handover> before = sameKey(retailerId, key);
        if (before.isPresent()) return before.get();
        return save(retailerId, key, r, null, false, userId);
    }

    /** Cash that goes back to the farm with the vehicle of a dispatch. */
    @Transactional
    public void giveWithVehicle(long retailerId, long dispatchId, BigDecimal amount, long userId) {
        save(retailerId, "dispatch-" + dispatchId, new GiveReq(amount, "CASH", null), dispatchId, false, userId);
    }

    @Transactional
    public Handover addPhoto(long id, long retailerId, byte[] bytes) {
        Handover h = lock(id);
        if (h.retailerId() != retailerId) throw ApiException.notFound("Payment");
        if (!"SENT".equals(h.status())) throw alreadyDecided();
        db.sql("UPDATE cash_handovers SET photo_file = ? WHERE id = ?").params(photos.saveCashPhoto(bytes), id).update();
        return get(id);
    }

    // ------------------------------------------------------------------ owner
    @Transactional
    public Handover decide(long id, DecideReq r, long userId) {
        Handover h = lock(id);
        if (!"SENT".equals(h.status())) throw alreadyDecided();
        BigDecimal got = !r.received() ? null : r.amount() == null ? h.amount() : r.amount();
        if (got != null && got.compareTo(h.amount()) > 0) throw ApiException.badRequest("The shop sent only ₹" + h.amount().toPlainString());
        db.sql("UPDATE cash_handovers SET status = ?, received_amount = ?, owner_note = ?, decided_by = ?, decided_at = NOW(3) WHERE id = ?")
                .params(got == null ? "NOT_RECEIVED" : "RECEIVED", got, blankToNull(r.note()), userId, id).update();
        if (got != null) ledger.add(Account.CASH, h.retailerId(), "HANDOVER", got.negate(), id, h.dispatchNo());
        BigDecimal less = got == null ? h.amount() : h.amount().subtract(got);
        notify.toRetailer(h.retailerId(), "PAYMENT_CASH_DECIDED",
                got == null ? "Owner did not get ₹" + h.amount().toPlainString() : "Owner got ₹" + got.toPlainString(),
                (less.signum() == 0 ? "Thank you." : "₹" + less.toPlainString() + (got == null ? " is" : " is short and") + " still with you in the account.")
                        + (blankToNull(r.note()) == null ? "" : " " + r.note().trim()), REF, h.retailerId());
        return get(id);
    }

    /** The owner took money that the shop has not written down. */
    @Transactional
    public Handover takenByOwner(long retailerId, String key, GiveReq r, long userId) {
        Optional<Handover> before = sameKey(retailerId, key);
        if (before.isPresent()) return before.get();
        Handover h = save(retailerId, key, r, null, true, userId);
        return decide(h.id(), new DecideReq(true, null, null), userId);
    }

    public Overview overview() {
        List<Shop> shops = db.sql("""
                SELECT r.id AS retailer_id, r.shop_name, COALESCE(l.balance, 0) AS balance, COALESCE(w.amount, 0) AS on_the_way,
                       h.decided_at AS last_at, h.received_amount AS last_amount
                FROM retailers r
                LEFT JOIN (SELECT retailer_id, SUM(amount) AS balance FROM shop_ledger WHERE account = 'CASH' GROUP BY retailer_id) l ON l.retailer_id = r.id
                LEFT JOIN (SELECT retailer_id, SUM(amount) AS amount FROM cash_handovers WHERE status = 'SENT' GROUP BY retailer_id) w ON w.retailer_id = r.id
                LEFT JOIN cash_handovers h ON h.id = (SELECT x.id FROM cash_handovers x WHERE x.retailer_id = r.id AND x.status = 'RECEIVED'
                                                      ORDER BY x.decided_at DESC, x.id DESC LIMIT 1)
                WHERE r.status = 'ACTIVE' OR COALESCE(l.balance, 0) <> 0 OR w.amount IS NOT NULL
                ORDER BY balance DESC, r.shop_name""").query(Shop.class).list();
        return new Overview(shops.stream().map(Shop::balance).reduce(BigDecimal.ZERO, BigDecimal::add), shops,
                db.sql(VIEW + "WHERE h.status = 'SENT' ORDER BY h.id").query(Handover.class).list());
    }

    // ------------------------------------------------------------------ both
    public Shop shop(long retailerId) {
        return overview().shops().stream().filter(s -> s.retailerId() == retailerId).findFirst().orElseGet(() -> {
            String name = db.sql("SELECT shop_name FROM retailers WHERE id = ?").param(retailerId).query(String.class).optional()
                    .orElseThrow(() -> ApiException.notFound("Retailer"));
            return new Shop(retailerId, name, BigDecimal.ZERO, BigDecimal.ZERO, null, null);
        });
    }

    /** Newest first; also those the owner did not get. */
    public List<Handover> handovers(long retailerId, int limit, int offset) {
        return db.sql(VIEW + "WHERE h.retailer_id = ? ORDER BY h.id DESC LIMIT ? OFFSET ?").params(retailerId, limit, offset).query(Handover.class).list();
    }

    /** {@code retailerId} is null for the owner. */
    public PhotoService.Photo photo(long id, Long retailerId) {
        record P(long retailerId, String photoFile) {}
        return db.sql("SELECT retailer_id, photo_file FROM cash_handovers WHERE id = ? AND photo_file IS NOT NULL").param(id).query(P.class).optional()
                .filter(p -> retailerId == null || p.retailerId() == retailerId).map(p -> photos.cashPhoto(p.photoFile()))
                .orElseThrow(() -> ApiException.notFound("Photo"));
    }

    /** The money that came with a dispatch, or null. */
    public Handover ofDispatch(long dispatchId) {
        return db.sql(VIEW + "WHERE h.dispatch_id = ?").param(dispatchId).query(Handover.class).optional().orElse(null);
    }

    private static final String VIEW = """
            SELECT h.id, h.retailer_id, r.shop_name, h.dispatch_id, d.dispatch_no, h.amount, h.received_amount, h.mode, h.reference,
                   h.photo_file IS NOT NULL AS has_photo, h.status, h.owner_note, h.by_owner, h.created_at, h.decided_at
            FROM cash_handovers h JOIN retailers r ON r.id = h.retailer_id LEFT JOIN stock_dispatches d ON d.id = h.dispatch_id
            """;

    private Handover get(long id) {
        return db.sql(VIEW + "WHERE h.id = ?").param(id).query(Handover.class).optional().orElseThrow(() -> ApiException.notFound("Payment"));
    }

    private Handover lock(long id) {
        db.sql("SELECT id FROM cash_handovers WHERE id = ? FOR UPDATE").param(id).query(Long.class).optional();
        return get(id);
    }

    private Optional<Handover> sameKey(long retailerId, String key) {
        if (key == null || key.isBlank() || key.length() > 64) throw ApiException.badRequest("Idempotency-Key header is required");
        // one at a time for each shop, so the same money cannot be given twice
        db.sql("SELECT id FROM retailers WHERE id = ? FOR UPDATE").param(retailerId).query(Long.class).optional()
                .orElseThrow(() -> ApiException.notFound("Retailer"));
        return db.sql(VIEW + "WHERE h.retailer_id = ? AND h.idempotency_key = ?").params(retailerId, key).query(Handover.class).optional();
    }

    private Handover save(long retailerId, String key, GiveReq r, Long dispatchId, boolean byOwner, long userId) {
        BigDecimal open = db.sql("SELECT COALESCE(SUM(amount), 0) FROM cash_handovers WHERE retailer_id = ? AND status = 'SENT'").param(retailerId)
                .query(BigDecimal.class).single();
        BigDecimal free = ledger.balance(Account.CASH, retailerId).subtract(open);
        if (r.amount().compareTo(free) > 0)
            throw ApiException.unprocessable("MORE_THAN_CASH", "Only ₹" + free.max(BigDecimal.ZERO).toPlainString() + " is left to give");
        var kh = new GeneratedKeyHolder();
        db.sql("INSERT INTO cash_handovers (retailer_id, dispatch_id, amount, mode, reference, by_owner, idempotency_key, created_by) VALUES (?,?,?,?,?,?,?,?)")
                .params(retailerId, dispatchId, r.amount(), r.mode(), blankToNull(r.reference()), byOwner, key, userId).update(kh);
        Handover h = get(kh.getKey().longValue());
        if (!byOwner)
            notify.toOwners("PAYMENT_CASH_SENT", h.shopName() + " sent ₹" + h.amount().toPlainString(),
                    (dispatchId != null ? "Cash with the vehicle of " + h.dispatchNo() : "CASH".equals(h.mode()) ? "In cash" : "By UPI or bank")
                            + ". Count it and confirm.", REF, retailerId);
        return h;
    }

    private static ApiException alreadyDecided() { return ApiException.conflict("INVALID_STATUS_TRANSITION", "The owner has already answered this"); }

    private static String blankToNull(String s) { return s == null || s.isBlank() ? null : s.trim(); }
}
