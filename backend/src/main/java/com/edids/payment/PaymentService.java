package com.edids.payment;

import com.edids.cash.ShopLedger;
import com.edids.cash.ShopLedger.Account;
import com.edids.common.ApiException;
import com.edids.notification.NotificationService;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.util.Map;

/**
 * COD and online payments. Payment status never drives order status: a failed payment leaves the order
 * CONFIRMED (BR-25, BR-41). Online payments become PAID only after signature or webhook verification (BR-43).
 */
@Service
public class PaymentService {
    private static final Logger log = LoggerFactory.getLogger(PaymentService.class);
    private final JdbcClient db;
    private final RazorpayClient rzp;
    private final NotificationService notify;
    private final ObjectMapper json;
    private final ShopLedger ledger;

    public PaymentService(JdbcClient db, RazorpayClient rzp, NotificationService notify, ObjectMapper json, ShopLedger ledger) {
        this.db = db; this.rzp = rzp; this.notify = notify; this.json = json; this.ledger = ledger;
    }

    record Ord(long id, String orderNo, long customerId, long retailerId, String status, String paymentMethod,
               String paymentStatus, BigDecimal grandTotal) {}

    private Ord lockOrder(long id) {
        return db.sql("""
                SELECT id, order_no, customer_id, retailer_id, status, payment_method, payment_status, grand_total
                FROM orders WHERE id = ? FOR UPDATE""").param(id).query(Ord.class).optional()
                .orElseThrow(() -> ApiException.notFound("Order"));
    }

    /** Called inside order placement. */
    @Transactional(propagation = Propagation.MANDATORY)
    public void createPending(long orderId, String method, BigDecimal amount) {
        if ("COD".equals(method)) {
            db.sql("INSERT INTO payments (order_id, method, amount, status) VALUES (?, 'COD', ?, 'PENDING')").params(orderId, amount).update();
        }
        // online: a payment row is created when the customer opens checkout
    }

    @Transactional
    public Map<String, Object> startOnline(long customerId, long orderId) {
        Ord o = lockOrder(orderId);
        if (o.customerId() != customerId) throw ApiException.notFound("Order");
        if (!"ONLINE".equals(o.paymentMethod())) throw ApiException.conflict("INVALID_PAYMENT_METHOD", "This is a cash on delivery order");
        if ("PAID".equals(o.paymentStatus())) throw ApiException.conflict("ALREADY_PAID", "Order is already paid");
        if ("CANCELLED".equals(o.status()) || "DELIVERED".equals(o.status()))
            throw ApiException.conflict("INVALID_STATUS", "Payment is not possible for this order now");
        long paise = o.grandTotal().movePointRight(2).longValueExact();
        String gwOrder = rzp.createOrder(paise, o.orderNo());
        db.sql("INSERT INTO payments (order_id, method, amount, status, gateway_order_id) VALUES (?, 'ONLINE', ?, 'PENDING', ?)")
                .params(orderId, o.grandTotal(), gwOrder).update();
        db.sql("UPDATE orders SET payment_status = 'PENDING' WHERE id = ? AND payment_status = 'FAILED'").param(orderId).update();
        return Map.of("gatewayOrderId", gwOrder, "amountPaise", paise, "currency", "INR", "keyId", rzp.keyId(), "orderNo", o.orderNo());
    }

    /** Checkout callback from the app. Webhook remains the final source of truth; this only speeds up the UI. */
    @Transactional
    public Map<String, Object> verifyCheckout(long customerId, String gwOrderId, String gwPaymentId, String signature) {
        Long orderId = db.sql("SELECT order_id FROM payments WHERE gateway_order_id = ?").param(gwOrderId).query(Long.class)
                .optional().orElseThrow(() -> ApiException.notFound("Payment"));
        Ord o = lockOrder(orderId);
        if (o.customerId() != customerId) throw ApiException.notFound("Payment");
        if (!rzp.checkoutSignatureValid(gwOrderId, gwPaymentId, signature))
            throw new ApiException(HttpStatus.BAD_REQUEST, "SIGNATURE_INVALID", "Payment could not be verified");
        markPaid(gwOrderId, gwPaymentId);
        return Map.of("orderId", orderId, "paymentStatus", lockOrder(orderId).paymentStatus());
    }

    @Transactional
    public void webhook(String body, String signature, String eventId) {
        if (!rzp.webhookSignatureValid(body, signature))
            throw new ApiException(HttpStatus.BAD_REQUEST, "SIGNATURE_INVALID", "Invalid webhook signature");
        JsonNode root;
        try { root = json.readTree(body); } catch (Exception e) { throw ApiException.badRequest("Invalid JSON"); }
        String event = root.path("event").asText();
        String id = eventId != null && !eventId.isBlank() ? eventId : event + ":" + root.path("created_at").asText() + ":"
                + root.path("payload").path("payment").path("entity").path("id").asText();
        try {
            db.sql("INSERT INTO payment_events (gateway_event_id, event_type, payload) VALUES (?,?,?)").params(id, event, body).update();
        } catch (DuplicateKeyException dup) {
            return; // already processed (AT-06)
        }
        JsonNode pay = root.path("payload").path("payment").path("entity");
        switch (event) {
            case "payment.captured", "order.paid" -> markPaid(pay.path("order_id").asText(), pay.path("id").asText());
            case "payment.failed" -> markFailed(pay.path("order_id").asText(), pay.path("id").asText(),
                    pay.path("error_description").asText("Payment failed"));
            case "refund.processed" -> refundDone(root.path("payload").path("refund").path("entity").path("payment_id").asText(), true);
            case "refund.failed" -> refundDone(root.path("payload").path("refund").path("entity").path("payment_id").asText(), false);
            default -> log.info("Ignoring Razorpay event {}", event);
        }
        db.sql("UPDATE payment_events SET processed = TRUE WHERE gateway_event_id = ?").param(id).update();
    }

    @Transactional(propagation = Propagation.MANDATORY)
    public void markPaid(String gwOrderId, String gwPaymentId) {
        record P(long id, long orderId, String status) {}
        P p = db.sql("SELECT id, order_id, status FROM payments WHERE gateway_order_id = ? FOR UPDATE").param(gwOrderId)
                .query(P.class).optional().orElse(null);
        if (p == null) { log.warn("Payment for unknown gateway order {}", gwOrderId); return; }
        Ord o = lockOrder(p.orderId());
        if ("PAID".equals(p.status()) || "REFUND_PENDING".equals(p.status()) || "REFUNDED".equals(p.status())) return;
        db.sql("UPDATE payments SET status = 'PAID', gateway_payment_id = ?, paid_at = NOW(3), failure_reason = NULL WHERE id = ?")
                .params(gwPaymentId, p.id()).update();
        if ("CANCELLED".equals(o.status())) {
            // customer paid after cancelling: refund straight away
            db.sql("UPDATE orders SET payment_status = 'PAID' WHERE id = ?").param(o.id()).update();
            refundOrder(o.id());
            return;
        }
        db.sql("UPDATE orders SET payment_status = 'PAID' WHERE id = ?").param(o.id()).update();
        notify.toUser(o.customerId(), "PAYMENT_SUCCESS", "Payment received", "₹" + o.grandTotal() + " received for order " + o.orderNo(), "ORDER", o.id());
    }

    private void markFailed(String gwOrderId, String gwPaymentId, String reason) {
        record P(long id, long orderId, String status) {}
        P p = db.sql("SELECT id, order_id, status FROM payments WHERE gateway_order_id = ? FOR UPDATE").param(gwOrderId)
                .query(P.class).optional().orElse(null);
        if (p == null || !"PENDING".equals(p.status())) return;
        Ord o = lockOrder(p.orderId());
        db.sql("UPDATE payments SET status = 'FAILED', gateway_payment_id = ?, failure_reason = ? WHERE id = ?")
                .params(gwPaymentId, reason.length() > 200 ? reason.substring(0, 200) : reason, p.id()).update();
        if ("PENDING".equals(o.paymentStatus())) {
            db.sql("UPDATE orders SET payment_status = 'FAILED' WHERE id = ?").param(o.id()).update();
            notify.toUser(o.customerId(), "PAYMENT_FAILED", "Payment failed",
                    "Your order " + o.orderNo() + " is still confirmed. Retry payment or pay cash on delivery.", "ORDER", o.id());
        }
    }

    /** Retailer records cash (or UPI to shop) collected at the door (FR-019). */
    @Transactional
    public void collectCod(long retailerId, long orderId, BigDecimal amount, String mode, long userId, boolean allowOnlineConversion) {
        Ord o = lockOrder(orderId);
        if (o.retailerId() != retailerId) throw ApiException.notFound("Order");
        if (!"OUT_FOR_DELIVERY".equals(o.status()) && !"DELIVERED".equals(o.status()))
            throw ApiException.conflict("INVALID_STATUS", "Cash can be recorded only at delivery");
        if ("PAID".equals(o.paymentStatus())) throw ApiException.conflict("ALREADY_PAID", "Order is already paid");
        if ("ONLINE".equals(o.paymentMethod()) && !allowOnlineConversion)
            throw ApiException.conflict("INVALID_PAYMENT_METHOD", "Online order: cash collection is disabled by the owner");
        if (amount.compareTo(o.grandTotal()) != 0)
            throw ApiException.unprocessable("AMOUNT_MISMATCH", "Collect exactly ₹" + o.grandTotal());
        int n = db.sql("""
                UPDATE payments SET status = 'PAID', collected_by = ?, collected_mode = ?, paid_at = NOW(3)
                WHERE order_id = ? AND method = 'COD' AND status = 'PENDING'""").params(userId, mode, orderId).update();
        if (n == 0) {
            db.sql("INSERT INTO payments (order_id, method, amount, status, collected_by, collected_mode, paid_at) VALUES (?, 'COD', ?, 'PAID', ?, ?, NOW(3))")
                    .params(orderId, amount, userId, mode).update();
            db.sql("UPDATE payments SET status = 'CANCELLED' WHERE order_id = ? AND method = 'ONLINE' AND status IN ('PENDING','FAILED')")
                    .param(orderId).update();
        }
        db.sql("UPDATE orders SET payment_status = 'PAID' WHERE id = ?").param(orderId).update();
        if ("CASH".equals(mode)) ledger.add(Account.CASH, retailerId, "DELIVERY", amount, orderId, o.orderNo());
    }

    /** Order cancelled: refund paid online money, close pending records (BR-44). */
    @Transactional(propagation = Propagation.MANDATORY)
    public void onOrderCancelled(long orderId) {
        Ord o = lockOrder(orderId);
        db.sql("UPDATE payments SET status = 'CANCELLED' WHERE order_id = ? AND status IN ('PENDING','FAILED')").param(orderId).update();
        if ("PAID".equals(o.paymentStatus())) {
            refundOrder(orderId);
        } else {
            db.sql("UPDATE orders SET payment_status = 'CANCELLED' WHERE id = ?").param(orderId).update();
        }
    }

    private void refundOrder(long orderId) {
        record P(long id, String method, String gatewayPaymentId, BigDecimal amount) {}
        P p = db.sql("SELECT id, method, gateway_payment_id, amount FROM payments WHERE order_id = ? AND status = 'PAID' ORDER BY id DESC LIMIT 1 FOR UPDATE")
                .param(orderId).query(P.class).optional().orElse(null);
        if (p == null || !"ONLINE".equals(p.method())) {
            // cash already collected: the shop gives it back to the customer
            ledger.takeBack(Account.CASH, "DELIVERY", orderId, "ORDER_CANCELLED");
            db.sql("UPDATE orders SET payment_status = 'PAID' WHERE id = ?").param(orderId).update();
            return;
        }
        db.sql("UPDATE payments SET status = 'REFUND_PENDING' WHERE id = ?").param(p.id()).update();
        db.sql("UPDATE orders SET payment_status = 'REFUND_PENDING' WHERE id = ?").param(orderId).update();
        try {
            String refundId = rzp.refund(p.gatewayPaymentId(), p.amount().movePointRight(2).longValueExact(), "ORD-" + orderId);
            db.sql("UPDATE payments SET gateway_refund_id = ? WHERE id = ?").params(refundId, p.id()).update();
        } catch (Exception e) {
            // stays REFUND_PENDING; owner can retry from the payments screen
            log.error("Refund call failed for order {}: {}", orderId, e.getMessage());
            notify.toOwners("REFUND_FAILED", "Refund needs attention", "Automatic refund failed for order id " + orderId, "ORDER", orderId);
        }
    }

    @Transactional
    public void retryRefund(long paymentId) {
        Long orderId = db.sql("SELECT order_id FROM payments WHERE id = ? AND status = 'REFUND_PENDING' AND gateway_refund_id IS NULL")
                .param(paymentId).query(Long.class).optional()
                .orElseThrow(() -> ApiException.conflict("INVALID_STATUS", "No pending refund to retry"));
        db.sql("UPDATE payments SET status = 'PAID' WHERE id = ?").param(paymentId).update();
        refundOrder(orderId);
    }

    private void refundDone(String gwPaymentId, boolean ok) {
        record P(long id, long orderId) {}
        P p = db.sql("SELECT id, order_id FROM payments WHERE gateway_payment_id = ? FOR UPDATE").param(gwPaymentId)
                .query(P.class).optional().orElse(null);
        if (p == null) return;
        Ord o = lockOrder(p.orderId());
        if (ok) {
            db.sql("UPDATE payments SET status = 'REFUNDED' WHERE id = ?").param(p.id()).update();
            db.sql("UPDATE orders SET payment_status = 'REFUNDED' WHERE id = ?").param(o.id()).update();
            notify.toUser(o.customerId(), "REFUND_DONE", "Refund processed", "₹" + o.grandTotal() + " refunded for order " + o.orderNo(), "ORDER", o.id());
        } else {
            notify.toOwners("REFUND_FAILED", "Refund failed", "Refund failed for order " + o.orderNo(), "ORDER", o.id());
        }
    }

    /** Reconciliation for missed webhooks: asks Razorpay about PENDING online payments older than 15 minutes. */
    @Transactional
    public int reconcile() {
        if (!rzp.enabled()) return 0;
        var pending = db.sql("""
                SELECT gateway_order_id FROM payments WHERE method = 'ONLINE' AND status = 'PENDING'
                AND created_at < NOW(3) - INTERVAL 15 MINUTE AND created_at > NOW(3) - INTERVAL 2 DAY LIMIT 100""")
                .query(String.class).list();
        int fixed = 0;
        for (String gw : pending) {
            try {
                for (JsonNode item : rzp.orderPayments(gw).path("items")) {
                    if ("captured".equals(item.path("status").asText())) { markPaid(gw, item.path("id").asText()); fixed++; break; }
                }
            } catch (Exception e) {
                log.warn("Reconcile failed for {}: {}", gw, e.getMessage());
            }
        }
        return fixed;
    }

    public java.util.List<Map<String, Object>> list(String status, String method, Long retailerId, int limit, int offset) {
        return db.sql("""
                SELECT p.id, p.order_id AS orderId, o.order_no AS orderNo, o.retailer_id AS retailerId, p.method, p.amount, p.status,
                       p.gateway_payment_id AS gatewayPaymentId, p.gateway_refund_id AS gatewayRefundId, p.collected_mode AS collectedMode,
                       p.paid_at AS paidAt, p.failure_reason AS failureReason, p.created_at AS createdAt
                FROM payments p JOIN orders o ON o.id = p.order_id
                WHERE (:s IS NULL OR p.status = :s) AND (:m IS NULL OR p.method = :m) AND (:r IS NULL OR o.retailer_id = :r)
                ORDER BY p.id DESC LIMIT :l OFFSET :o""")
                .param("s", status).param("m", method).param("r", retailerId).param("l", limit).param("o", offset)
                .query().listOfRows();
    }
}
