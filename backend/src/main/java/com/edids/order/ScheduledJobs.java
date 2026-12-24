package com.edids.order;

import com.edids.catalog.BaseUnit;
import com.edids.common.SettingsService;
import com.edids.inventory.InventoryService;
import com.edids.notification.NotificationService;
import com.edids.payment.PaymentService;
import com.edids.auth.SmsSender;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import java.util.List;

/** Background jobs. Designed for a single backend instance (SRS 10.5). */
@Component
public class ScheduledJobs {
    private static final Logger log = LoggerFactory.getLogger(ScheduledJobs.class);
    private final JdbcClient db;
    private final InventoryService inv;
    private final OrderService orders;
    private final PaymentService payments;
    private final NotificationService notify;
    private final SettingsService settings;
    private final SmsSender sms;

    public ScheduledJobs(JdbcClient db, InventoryService inv, OrderService orders, PaymentService payments,
                         NotificationService notify, SettingsService settings, SmsSender sms) {
        this.db = db; this.inv = inv; this.orders = orders; this.payments = payments;
        this.notify = notify; this.settings = settings; this.sms = sms;
    }

    /** FR-033: hourly and just after midnight. */
    @Scheduled(cron = "${edids.jobs.expiry-cron:0 5 * * * *}", zone = "${edids.business-zone:Asia/Kolkata}")
    public void expiry() {
        List<Long> ids = inv.expireDueBatches();
        for (long id : ids) {
            String code = db.sql("SELECT batch_code FROM egg_batches WHERE id = ?").param(id).query(String.class).single();
            notify.toOwners("BATCH_EXPIRED", "Batch expired", code + " reached best-before and was blocked.", "BATCH", id);
            db.sql("SELECT DISTINCT retailer_id FROM retailer_inventory WHERE batch_id = ? AND on_hand_qty > 0").param(id).query(Long.class).list()
                    .forEach(r -> notify.toRetailer(r, "BATCH_EXPIRED", "Expired stock", "Batch " + code + " expired. Keep it aside.", "BATCH", id));
            // OD-14: reserved eggs on an expired batch need a decision
            db.sql("""
                    SELECT DISTINCT o.id FROM orders o JOIN order_items oi ON oi.order_id = o.id JOIN order_item_batches oib ON oib.order_item_id = oi.id
                    WHERE oib.batch_id = ? AND o.status IN ('CONFIRMED','ACCEPTED_BY_RETAILER','PREPARING','OUT_FOR_DELIVERY','DELIVERY_FAILED')""")
                    .param(id).query(Long.class).list()
                    .forEach(o -> notify.toOwners("RESERVED_STOCK_EXPIRED", "Order has expired eggs",
                            "An open order holds eggs from expired batch " + code + ". Reassign or cancel it.", "ORDER", o));
        }
        if (!ids.isEmpty()) log.info("Expired {} batches", ids.size());
    }

    /** FR-034: low stock per shop and farm, near-expiry; each alert at most once per 12 hours. */
    @Scheduled(fixedDelayString = "${edids.jobs.low-stock-ms:1800000}", initialDelay = 60000)
    public void lowStock() {
        record Low(long retailerId, String shopName, long productId, String productName, int available, int threshold, BaseUnit baseUnit) {}
        db.sql("""
                SELECT r.id AS retailer_id, r.shop_name, p.id AS product_id, p.name AS product_name,
                       COALESCE(SUM(IF(b.status='ACTIVE' AND b.best_before_date > CURDATE(), ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty, 0)),0) AS available,
                       p.low_stock_threshold AS threshold, p.base_unit
                FROM retailers r CROSS JOIN products p
                LEFT JOIN retailer_inventory ri ON ri.retailer_id = r.id AND ri.product_id = p.id
                LEFT JOIN egg_batches b ON b.id = ri.batch_id
                WHERE r.status = 'ACTIVE' AND p.status = 'ACTIVE'
                GROUP BY r.id, r.shop_name, p.id, p.name, p.low_stock_threshold, p.base_unit
                HAVING available < threshold AND (p.base_unit = 'EGG' OR COUNT(ri.id) > 0)""").query(Low.class).list().forEach(l -> {
            long ref = l.retailerId() * 100_000 + l.productId();
            if (notify.recentlySent("LOW_STOCK", "RETAILER_PRODUCT", ref, 12)) return;
            String msg = l.productName() + ": only " + l.baseUnit().text(l.available()) + " left at " + l.shopName();
            notify.toOwners("LOW_STOCK", "Low stock", msg, "RETAILER_PRODUCT", ref);
            notify.toRetailer(l.retailerId(), "LOW_STOCK", "Low stock", msg, "RETAILER_PRODUCT", ref);
        });
        db.sql("""
                SELECT b.id, b.batch_code, b.best_before_date FROM egg_batches b JOIN products p ON p.id = b.product_id
                WHERE b.status = 'ACTIVE' AND b.best_before_date <= CURDATE() + INTERVAL p.near_expiry_days DAY""")
                .query(rs -> {
                    long id = rs.getLong(1);
                    if (notify.recentlySent("NEAR_EXPIRY", "BATCH", id, 24)) return;
                    notify.toOwners("NEAR_EXPIRY", "Batch near expiry", rs.getString(2) + " best-before " + rs.getDate(3), "BATCH", id);
                });
    }

    /** OD-03: alert when a shop has not accepted within the timeout; SMS fallback to the shop. */
    @Scheduled(fixedDelay = 60000, initialDelay = 30000)
    public void acceptTimeout() {
        int min = settings.integer("retailer_accept_timeout_min", 5);
        record Late(long id, String orderNo, long retailerId, String contactMobile) {}
        db.sql("""
                SELECT o.id, o.order_no, o.retailer_id, r.contact_mobile FROM orders o JOIN retailers r ON r.id = o.retailer_id
                WHERE o.status = 'CONFIRMED' AND o.updated_at < NOW(3) - INTERVAL ? MINUTE""").param(min).query(Late.class).list()
                .forEach(l -> {
                    if (notify.recentlySent("ORDER_NOT_ACCEPTED", "ORDER", l.id(), 1)) return;
                    notify.toOwners("ORDER_NOT_ACCEPTED", "Order not accepted", l.orderNo() + " not accepted in " + min + " min. Reassign?", "ORDER", l.id());
                    notify.toRetailer(l.retailerId(), "ORDER_NOT_ACCEPTED", "Please accept order", l.orderNo() + " is waiting for you", "ORDER", l.id());
                    try { sms.send(l.contactMobile(), "EggDrop: new order " + l.orderNo() + " is waiting. Open the app to accept."); }
                    catch (Exception e) { log.warn("SMS fallback failed: {}", e.getMessage()); }
                });
    }

    /** OD-06: failed deliveries not re-attempted within the window are cancelled and stock released. */
    @Scheduled(fixedDelay = 1800000, initialDelay = 120000)
    public void failedDeliveries() {
        db.sql("SELECT id FROM orders WHERE status = 'DELIVERY_FAILED' AND failed_at < NOW(3) - INTERVAL 12 HOUR").query(Long.class).list()
                .forEach(id -> {
                    try { orders.systemCancel(id, "Delivery failed and not re-attempted"); }
                    catch (Exception e) { log.error("Auto-cancel of failed order {} failed", id, e); }
                });
    }

    /** OD-05: optional auto-cancel of unpaid online orders (off when setting is 0). */
    @Scheduled(fixedDelay = 300000, initialDelay = 90000)
    public void unpaidOnline() {
        int min = settings.integer("unpaid_online_auto_cancel_min", 0);
        if (min <= 0) return;
        db.sql("""
                SELECT id FROM orders WHERE payment_method = 'ONLINE' AND payment_status IN ('PENDING','FAILED')
                AND status IN ('CONFIRMED','ACCEPTED_BY_RETAILER') AND confirmed_at < NOW(3) - INTERVAL ? MINUTE""").param(min)
                .query(Long.class).list().forEach(id -> {
                    try { orders.systemCancel(id, "Online payment not completed"); }
                    catch (Exception e) { log.error("Auto-cancel of unpaid order {} failed", id, e); }
                });
    }

    @Scheduled(fixedDelay = 300000, initialDelay = 60000)
    public void reconcilePayments() {
        int n = payments.reconcile();
        if (n > 0) log.info("Reconciled {} payments from Razorpay", n);
    }

    /** Housekeeping: old OTPs and expired refresh tokens. */
    @Scheduled(cron = "0 30 3 * * *", zone = "${edids.business-zone:Asia/Kolkata}")
    public void cleanup() {
        db.sql("DELETE FROM otp_requests WHERE created_at < NOW(3) - INTERVAL 2 DAY").update();
        db.sql("DELETE FROM refresh_tokens WHERE expires_at < NOW(3) - INTERVAL 1 DAY").update();
    }
}
