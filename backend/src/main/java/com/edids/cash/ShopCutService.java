package com.edids.cash;

import com.edids.cash.ShopLedger.Account;
import com.edids.common.ApiException;
import com.edids.notification.NotificationService;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;

/**
 * What the owner pays a shop for its sales. The cut is written down at the moment of the sale with the rate of that moment, so a new
 * rate never changes old sales. How the customer paid makes no difference.
 */
@Service
public class ShopCutService {
    private static final BigDecimal HUNDRED = BigDecimal.valueOf(100), TRAY = BigDecimal.valueOf(30);
    private final JdbcClient db;
    private final ShopLedger ledger;
    private final NotificationService notify;

    public ShopCutService(JdbcClient db, ShopLedger ledger, NotificationService notify) { this.db = db; this.ledger = ledger; this.notify = notify; }

    /** PERCENT of the price of the items, or rupees for each egg or piece, or for each 30 eggs. */
    public record CutReq(@NotBlank @Pattern(regexp = "NONE|PERCENT|PIECE|TRAY") String kind,
                         @NotNull @DecimalMin("0") @Digits(integer = 6, fraction = 2) BigDecimal rate) {}

    /** {@code kind} is null as long as the admin has not set a cut. {@code due} is what the owner still has to pay. */
    public record Cut(String kind, BigDecimal rate, BigDecimal due) {}

    private record Rate(String kind, BigDecimal rate) {}
    private record Sold(BigDecimal value, BigDecimal eggs, BigDecimal pieces) {}

    public Cut get(long retailerId) {
        Rate r = rate(retailerId);
        return new Cut(r == null ? null : r.kind(), r == null ? null : r.rate(), ledger.balance(Account.CUT, retailerId));
    }

    @Transactional
    public Cut set(long retailerId, CutReq r, long userId) {
        lock(retailerId);
        if ("PERCENT".equals(r.kind()) && r.rate().compareTo(HUNDRED) > 0) throw ApiException.badRequest("The cut cannot be more than 100%");
        if (!"NONE".equals(r.kind()) && r.rate().signum() == 0) throw ApiException.badRequest("Write the cut");
        db.sql("INSERT INTO shop_cuts (retailer_id, kind, rate, created_by) VALUES (?,?,?,?)")
                .params(retailerId, r.kind(), "NONE".equals(r.kind()) ? BigDecimal.ZERO : r.rate(), userId).update();
        return get(retailerId);
    }

    @Transactional
    public void orderDelivered(long orderId, long retailerId, String orderNo) {
        add(retailerId, "DELIVERY", orderId, orderNo, db.sql("""
                SELECT SUM(i.line_total) AS value, SUM(IF(p.base_unit = 'EGG', i.egg_qty, 0)) AS eggs, SUM(IF(p.base_unit = 'PIECE', i.egg_qty, 0)) AS pieces
                FROM order_items i JOIN products p ON p.id = i.product_id WHERE i.order_id = ?""").param(orderId).query(Sold.class).single());
    }

    /** A discount lowers the value of the sale. */
    @Transactional
    public void counterSale(long saleId, long retailerId, String saleNo) {
        add(retailerId, "COUNTER", saleId, saleNo, db.sql("""
                SELECT MAX(s.grand_total) AS value, SUM(IF(p.base_unit = 'EGG', i.egg_qty, 0)) AS eggs, SUM(IF(p.base_unit = 'PIECE', i.egg_qty, 0)) AS pieces
                FROM counter_sales s JOIN counter_sale_items i ON i.sale_id = s.id JOIN products p ON p.id = i.product_id
                WHERE s.id = ?""").param(saleId).query(Sold.class).single());
    }

    @Transactional
    public Cut pay(long retailerId, String key, ShopCashService.GiveReq r, long userId) {
        if (key == null || key.isBlank() || key.length() > 64) throw ApiException.badRequest("Idempotency-Key header is required");
        lock(retailerId);
        boolean paidBefore = db.sql("SELECT COUNT(*) FROM shop_cut_payments WHERE retailer_id = ? AND idempotency_key = ?").params(retailerId, key)
                .query(Long.class).single() > 0;
        if (paidBefore) return get(retailerId);
        BigDecimal due = ledger.balance(Account.CUT, retailerId);
        if (r.amount().compareTo(due) > 0)
            throw ApiException.unprocessable("MORE_THAN_DUE", "Only ₹" + due.max(BigDecimal.ZERO).toPlainString() + " is to be paid");
        var kh = new GeneratedKeyHolder();
        db.sql("INSERT INTO shop_cut_payments (retailer_id, amount, mode, reference, idempotency_key, created_by) VALUES (?,?,?,?,?,?)")
                .params(retailerId, r.amount(), r.mode(), r.reference() == null || r.reference().isBlank() ? null : r.reference().trim(), key, userId).update(kh);
        ledger.add(Account.CUT, retailerId, "PAID", r.amount().negate(), kh.getKey().longValue(), null);
        notify.toRetailer(retailerId, "PAYMENT_CUT_PAID", "Owner paid your cut: ₹" + r.amount().toPlainString(),
                "₹" + due.subtract(r.amount()).toPlainString() + " of your cut is left.", "SHOP_CASH", retailerId);
        return get(retailerId);
    }

    private void add(long retailerId, String type, long refId, String refNo, Sold s) {
        Rate r = rate(retailerId);
        if (r == null) return;
        BigDecimal cut = switch (r.kind()) {
            case "PERCENT" -> s.value().multiply(r.rate()).divide(HUNDRED, 2, RoundingMode.HALF_UP);
            case "PIECE" -> s.eggs().add(s.pieces()).multiply(r.rate());
            case "TRAY" -> s.eggs().multiply(r.rate()).divide(TRAY, 2, RoundingMode.HALF_UP);
            default -> BigDecimal.ZERO;
        };
        ledger.add(Account.CUT, retailerId, type, cut, refId, refNo);
    }

    private Rate rate(long retailerId) {
        return db.sql("SELECT kind, rate FROM shop_cuts WHERE retailer_id = ? ORDER BY id DESC LIMIT 1").param(retailerId).query(Rate.class).optional().orElse(null);
    }

    private void lock(long retailerId) {
        db.sql("SELECT id FROM retailers WHERE id = ? FOR UPDATE").param(retailerId).query(Long.class).optional()
                .orElseThrow(() -> ApiException.notFound("Retailer"));
    }
}
