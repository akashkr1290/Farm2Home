package com.edids.order;

import com.edids.cash.ShopCutService;
import com.edids.catalog.BaseUnit;
import com.edids.catalog.CatalogService;
import com.edids.complaint.ComplaintService;
import com.edids.common.Geo;
import com.edids.common.ApiException;
import com.edids.common.BusinessDays;
import com.edids.common.SettingsService;
import com.edids.delivery.DeliveryChargeService;
import com.edids.inventory.InventoryService;
import com.edids.inventory.InventoryService.Allocation;
import com.edids.inventory.InventoryService.Ref;
import com.edids.notification.NotificationService;
import com.edids.payment.PaymentService;
import com.edids.photo.PhotoService;
import com.edids.security.AuthUser;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.security.SecureRandom;
import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.*;

import static com.edids.order.OrderStatus.*;

/** Order placement with atomic stock reservation, lifecycle, cancellation and reassignment (SRS 3.6, 4.4, 4.6). */
@Service
public class OrderService {
    static final String WRONG_OTP = "DELIVERY_CODE_INVALID";
    private static final int MAX_OTP_FAILURES = 5;
    private final JdbcClient db;
    private final InventoryService inv;
    private final AssignmentService assign;
    private final PaymentService payments;
    private final NotificationService notify;
    private final SettingsService settings;
    private final ObjectMapper json;
    private final PhotoService photos;
    private final DeliveryChargeService charges;
    private final CatalogService catalog;
    private final DeliveryTimeService times;
    private final BusinessDays days;
    private final SecureRandom random = new SecureRandom();

    private final ShopCutService cuts;

    public OrderService(JdbcClient db, InventoryService inv, AssignmentService assign, PaymentService payments,
                        NotificationService notify, SettingsService settings, ObjectMapper json, PhotoService photos,
                        DeliveryChargeService charges, CatalogService catalog, DeliveryTimeService times, BusinessDays days,
                        ShopCutService cuts) {
        this.cuts = cuts;
        this.days = days; this.times = times; this.catalog = catalog; this.db = db; this.inv = inv; this.assign = assign; this.payments = payments;
        this.notify = notify; this.settings = settings; this.json = json; this.photos = photos; this.charges = charges;
    }

    record Addr(long id, long userId, String addressLine1, String addressLine2, String landmark, String locality, String city,
                String pincode, BigDecimal latitude, BigDecimal longitude, boolean isDeleted) {}

    /** One size of one variety. */
    record Prod(long id, String name, String saleUnit, int unitSize, BigDecimal price) {}

    Addr address(long customerId, long addressId) {
        Addr a = db.sql("""
                SELECT id, user_id, address_line1, address_line2, landmark, locality, city, pincode, latitude, longitude, is_deleted
                FROM customer_addresses WHERE id = ?""").param(addressId).query(Addr.class).optional().orElse(null);
        if (a == null || a.userId() != customerId || a.isDeleted()) throw ApiException.notFound("Address");
        return a;
    }

    // ------------------------------------------------------------------ availability
    public List<OrderDtos.Shop> shops(double lat, double lng) {
        BigDecimal min = settings.money("min_order_value", "50");
        DeliveryChargeService.Now d = charges.now();
        Set<Long> open = new HashSet<>();
        assign.eligible(lat, lng, true).forEach(c -> open.add(c.id()));
        Map<Long, Double> ratings = new HashMap<>();
        db.sql("SELECT retailer_id, ROUND(AVG(rating), 1) FROM customer_feedback GROUP BY retailer_id").query(rs -> { ratings.put(rs.getLong(1), rs.getDouble(2)); });
        return assign.eligible(lat, lng, false).stream().map(c -> new OrderDtos.Shop(c.id(), c.shopName(), c.address(), c.contactMobile(),
                c.latitude(), c.longitude(), round(c.distanceKm()), times.totalMinutes(c.distanceKm()) + " min", d.forDistance(c.distanceKm()), d.freeAbove(), min,
                c.openingTime(), c.closingTime(), open.contains(c.id()),
                inv.availableByProduct(c.id()).values().stream().anyMatch(v -> v > 0), ratings.get(c.id()))).toList();
    }

    /** Stock of the shop the customer chose, or of the nearest one when none is chosen or the chosen one cannot deliver now. */
    public OrderDtos.Availability availability(double lat, double lng, Long retailerId) {
        BigDecimal min = settings.money("min_order_value", "50");
        DeliveryChargeService.Now d = charges.now();
        var all = assign.eligible(lat, lng, false);
        if (all.isEmpty()) {
            return new OrderDtos.Availability(false, null, null, null, null, min, d.firstKm(), d.freeAbove(), d.from(), d.until(), List.of(), "NOT_SERVICEABLE");
        }
        var open = assign.eligible(lat, lng, true);
        if (open.isEmpty()) {
            return new OrderDtos.Availability(false, null, null, null, null, min, d.firstKm(), d.freeAbove(), d.from(), d.until(), List.of(), "SHOP_CLOSED");
        }
        // show the nearest open shop that has any stock; fall back to the nearest one
        AssignmentService.Candidate pick = open.stream().filter(c -> retailerId != null && c.id() == retailerId).findFirst().orElse(null);
        for (var c : open) {
            if (pick != null) break;
            if (inv.availableByProduct(c.id()).values().stream().anyMatch(v -> v > 0)) pick = c;
        }
        if (pick == null) pick = open.getFirst();
        final long rid = pick.id();
        Map<Long, Integer> avail = inv.availableByProduct(rid);
        var sizes = catalog.sizes(null);
        List<OrderDtos.ProductAvailability> products = db.sql("""
                SELECT p.id, p.name, p.name_hi, p.sale_unit, p.unit_size, p.current_price, p.image_url, p.base_unit,
                       (SELECT b.collection_date FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id
                         WHERE ri.retailer_id = :r AND ri.product_id = p.id AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE()
                           AND ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty > 0 ORDER BY b.best_before_date, ri.id LIMIT 1) AS cdate,
                       (SELECT b.best_before_date FROM retailer_inventory ri JOIN egg_batches b ON b.id = ri.batch_id
                         WHERE ri.retailer_id = :r AND ri.product_id = p.id AND b.status = 'ACTIVE' AND b.best_before_date > CURDATE()
                           AND ri.on_hand_qty - ri.reserved_qty - ri.blocked_qty > 0 ORDER BY b.best_before_date, ri.id LIMIT 1) AS bdate
                FROM products p WHERE p.status = 'ACTIVE' ORDER BY p.name""").param("r", rid)
                .query((rs, i) -> new OrderDtos.ProductAvailability(rs.getLong("id"), rs.getString("name"), rs.getString("name_hi"),
                        rs.getString("sale_unit"), rs.getInt("unit_size"), rs.getBigDecimal("current_price"), rs.getString("image_url"),
                        avail.getOrDefault(rs.getLong("id"), 0) / rs.getInt("unit_size"),
                        rs.getObject("cdate", LocalDate.class), rs.getObject("bdate", LocalDate.class),
                        avail.getOrDefault(rs.getLong("id"), 0), sizes.getOrDefault(rs.getLong("id"), List.of()),
                        BaseUnit.valueOf(rs.getString("base_unit"))))
                .list();
        return new OrderDtos.Availability(true, rid, pick.shopName(), round(pick.distanceKm()), times.totalMinutes(pick.distanceKm()) + " min", min, d.forDistance(pick.distanceKm()), d.freeAbove(), d.from(), d.until(), products, null);
    }

    // ------------------------------------------------------------------ placement
    /**
     * Places an order in one transaction: tries the chosen shop, or eligible open retailers nearest first, locks the shop's stock rows,
     * and confirms only if every line can be reserved. Never waits for payment (BR-25).
     */
    @Transactional
    public OrderDtos.Order place(long customerId, String idemKey, OrderDtos.PlaceReq req) {
        if (idemKey == null || idemKey.isBlank() || idemKey.length() > 64) throw ApiException.badRequest("Idempotency-Key header is required");
        Optional<Long> existing = db.sql("SELECT id FROM orders WHERE customer_id = ? AND idempotency_key = ?")
                .params(customerId, idemKey).query(Long.class).optional();
        if (existing.isPresent()) return get(existing.get());

        Addr a = address(customerId, req.addressId());
        int maxUnits = settings.integer("max_units_per_item", 50);

        Map<Prod, Integer> units = new LinkedHashMap<>();
        for (var i : req.items()) units.merge(size(i.productId(), i.saleUnit()), i.unitCount(), Integer::sum);
        Map<Long, Integer> eggs = new TreeMap<>(); // all sizes of a variety use the same eggs
        BigDecimal itemsTotal = BigDecimal.ZERO;
        for (var e : units.entrySet()) {
            Prod p = e.getKey();
            if (e.getValue() > maxUnits) throw ApiException.badRequest("Maximum " + maxUnits + " units of " + p.name() + " per order");
            eggs.merge(p.id(), e.getValue() * p.unitSize(), Integer::sum);
            itemsTotal = itemsTotal.add(p.price().multiply(BigDecimal.valueOf(e.getValue())));
        }
        BigDecimal min = settings.money("min_order_value", "50");
        if (itemsTotal.compareTo(min) < 0) throw ApiException.unprocessable("BELOW_MINIMUM_ORDER", "Minimum order is ₹" + min);
        var candidates = assign.eligible(a.latitude().doubleValue(), a.longitude().doubleValue(), true);
        if (candidates.isEmpty()) {
            boolean any = !assign.eligible(a.latitude().doubleValue(), a.longitude().doubleValue(), false).isEmpty();
            throw any ? ApiException.unprocessable("SHOP_CLOSED", "Shops near you are closed right now")
                      : ApiException.unprocessable("NOT_SERVICEABLE", "We do not deliver to this address yet");
        }
        if (req.retailerId() != null) {
            candidates = candidates.stream().filter(c -> c.id() == req.retailerId()).toList();
            if (candidates.isEmpty()) throw ApiException.unprocessable("SHOP_CLOSED", "This shop cannot deliver to you right now. Please choose another shop.");
        }
        AssignmentService.Candidate chosen = null;
        for (var c : candidates) {
            if (inv.lockAndCheck(c.id(), eggs)) { chosen = c; break; }
        }
        if (chosen == null) {
            Map<Long, Integer> best = inv.availableByProduct(candidates.getFirst().id());
            List<Map<String, Object>> details = new ArrayList<>();
            for (var e : units.entrySet()) {
                Prod p = e.getKey();
                int free = best.getOrDefault(p.id(), 0);
                if (free < eggs.get(p.id()))
                    details.add(Map.of("productId", p.id(), "saleUnit", p.saleUnit(), "requested", e.getValue(),
                            "available", free / p.unitSize(), "availableEggs", free));
            }
            throw new ApiException(HttpStatus.CONFLICT, "INSUFFICIENT_STOCK", req.retailerId() != null ? "This shop does not have enough stock" : "Not enough stock near you for this order", details);
        }

        BigDecimal charge = charges.now().forOrder(itemsTotal, chosen.distanceKm());
        if (req.expectedDeliveryCharge() != null && req.expectedDeliveryCharge().compareTo(charge) != 0)
            throw ApiException.conflict("DELIVERY_CHARGE_CHANGED", "The delivery charge is now ₹" + charge.stripTrailingZeros().toPlainString() + ". Please check the new total.");
        BigDecimal grand = itemsTotal.add(charge);

        var kh = new GeneratedKeyHolder();
        String code = String.format("%04d", random.nextInt(10_000));
        db.sql("""
                INSERT INTO orders (order_no, customer_id, address_id, delivery_address_snapshot, retailer_id, status, payment_method,
                    payment_status, items_total, delivery_charge, grand_total, idempotency_key, delivery_code, confirmed_at)
                VALUES (CONCAT('TMP-', UUID_SHORT()),?,?,?,?, 'CONFIRMED', ?, 'PENDING', ?,?,?,?,?, NOW(3))""")
                .params(customerId, a.id(), snapshot(a), chosen.id(), req.paymentMethod(), itemsTotal, charge, grand, idemKey, code)
                .update(kh);
        long orderId = kh.getKey().longValue();
        String orderNo = "ORD-" + LocalDate.now().format(DateTimeFormatter.BASIC_ISO_DATE) + "-" + String.format("%05d", orderId);
        db.sql("UPDATE orders SET order_no = ? WHERE id = ?").params(orderNo, orderId).update();

        for (var e : units.entrySet()) {
            Prod p = e.getKey();
            int u = e.getValue(), eggQty = u * p.unitSize();
            var ik = new GeneratedKeyHolder();
            db.sql("""
                    INSERT INTO order_items (order_id, product_id, product_name_snapshot, sale_unit, unit_count, egg_qty, unit_price, line_total)
                    VALUES (?,?,?,?,?,?,?,?)""")
                    .params(orderId, p.id(), p.name(), p.saleUnit(), u, eggQty, p.price(), p.price().multiply(BigDecimal.valueOf(u)))
                    .update(ik);
            List<Allocation> al = inv.reserve(chosen.id(), p.id(), eggQty, Ref.of("ORDER", orderId), customerId);
            if (al == null) throw new IllegalStateException("Stock changed under lock"); // cannot happen: rows are locked
            saveAllocations(ik.getKey().longValue(), al);
        }
        db.sql("INSERT INTO retailer_allocations (order_id, retailer_id, allocation_type, distance_km) VALUES (?,?, 'AUTO', ?)")
                .params(orderId, chosen.id(), round(chosen.distanceKm())).update();
        db.sql("INSERT INTO deliveries (order_id, retailer_id, attempt_no) VALUES (?,?,1)").params(orderId, chosen.id()).update();
        history(orderId, null, CONFIRMED, customerId, "CUSTOMER", null);
        payments.createPending(orderId, req.paymentMethod(), grand);

        notify.toRetailer(chosen.id(), "NEW_ORDER", "New order " + orderNo,
                "₹" + grand + " · " + req.paymentMethod() + " · " + Optional.ofNullable(a.locality()).orElse(a.city()), "ORDER", orderId);
        notify.toUser(customerId, "ORDER_CONFIRMED", "Order confirmed",
                "Order " + orderNo + " is confirmed. It arrives in about " + times.totalMinutes(chosen.distanceKm()) + " min.", "ORDER", orderId);
        if (chosen.autoAccept()) {
            setStatus(orderId, CONFIRMED, ACCEPTED, null, "SYSTEM", "Auto-accept");
        }
        return get(orderId);
    }

    /** The variety in the asked size, or in its main size when the app names none. */
    private Prod size(long productId, String saleUnit) {
        var p = catalog.get(productId);
        if (!"ACTIVE".equals(p.status())) throw ApiException.unprocessable("PRODUCT_INACTIVE", p.name() + " is not available");
        String unit = saleUnit == null ? p.saleUnit() : saleUnit;
        return p.sizes().stream().filter(s -> s.saleUnit().equals(unit)).findFirst()
                .map(s -> new Prod(p.id(), p.name(), s.saleUnit(), s.unitSize(), s.price()))
                .orElseThrow(() -> ApiException.unprocessable("SIZE_NOT_SOLD", p.name() + " is not sold in this size now"));
    }

    // ------------------------------------------------------------------ retailer actions
    @Transactional
    public OrderDtos.Order retailerAccept(long orderId, AuthUser u) {
        long rid = u.requireRetailer();
        O o = lock(orderId);
        if (o.retailerId() != rid) throw ApiException.notFound("Order");
        requireTransition(o.status(), ACCEPTED);
        setStatus(orderId, o.status(), ACCEPTED, u.id(), "RETAILER", null);
        notify.toUser(o.customerId(), "ORDER_ACCEPTED", "Order accepted", "The shop has accepted order " + o.orderNo(), "ORDER", orderId);
        return getForRetailer(orderId, rid);
    }

    @Transactional
    public OrderDtos.Order retailerStatus(long orderId, OrderDtos.StatusReq r, AuthUser u) {
        long rid = u.requireRetailer();
        O o = lock(orderId);
        if (o.retailerId() != rid) throw ApiException.notFound("Order");
        String to = r.status();
        requireTransition(o.status(), to);
        switch (to) {
            case PREPARING -> setStatus(orderId, o.status(), to, u.id(), "RETAILER", r.remarks());
            case OUT -> {
                setStatus(orderId, o.status(), to, u.id(), "RETAILER", r.remarks());
                int attempt = FAILED.equals(o.status()) ? nextAttempt(orderId) : currentAttempt(orderId);
                if (FAILED.equals(o.status())) {
                    photos.remove(orderId, PhotoService.Kind.DELIVERY); // the next visit needs its own photo
                    db.sql("INSERT INTO deliveries (order_id, retailer_id, attempt_no) VALUES (?,?,?)").params(orderId, rid, attempt).update();
                }
                db.sql("UPDATE deliveries SET out_for_delivery_at = NOW(3), delivered_by_user_id = ? WHERE order_id = ? AND attempt_no = ?")
                        .params(u.id(), orderId, attempt).update();
                long left = Math.max(1, Duration.between(LocalDateTime.now(), get(orderId).expectedAt()).plusSeconds(59).toMinutes());
                notify.toUser(o.customerId(), "OUT_FOR_DELIVERY", "Your order arrives in about " + left + " min",
                        "Order " + o.orderNo() + " is out for delivery. Please stay near your phone. Check the items, then give the OTP " + o.deliveryCode() + " to the shop.", "ORDER", orderId);
            }
            case DELIVERED -> {
                if (photos.find(orderId, PhotoService.Kind.DELIVERY).isEmpty())
                    throw ApiException.unprocessable("DELIVERY_PHOTO_REQUIRED", "Take a photo of the delivery first. If you cannot, please update the app.");
                if (o.otpFailures() >= MAX_OTP_FAILURES)
                    throw ApiException.unprocessable("DELIVERY_CODE_LOCKED", "Wrong OTP too many times. Ask the owner to close this order.");
                if (r.deliveryCode() == null) throw ApiException.unprocessable("DELIVERY_CODE_REQUIRED", "Enter the OTP from the customer");
                if (!r.deliveryCode().equals(o.deliveryCode())) throw ApiException.unprocessable(WRONG_OTP, "The OTP does not match");
                delivered(o, u.id(), "RETAILER", r.remarks());
            }
            case FAILED -> {
                if (r.failureReason() == null) throw ApiException.badRequest("failureReason is required");
                boolean damaged = "DAMAGED".equals(r.failureReason());
                if (damaged) inv.writeOffReserved(allocations(orderId), Ref.of("ORDER", orderId), u.id());
                // otherwise eggs stay reserved for a same-day re-attempt; cancellation (manual or auto job) releases them
                setStatus(orderId, o.status(), to, u.id(), "RETAILER", r.failureReason());
                db.sql("UPDATE deliveries SET failed_at = NOW(3), failure_reason = ?, remarks = ? WHERE order_id = ? AND attempt_no = ?")
                        .params(r.failureReason(), r.remarks(), orderId, currentAttempt(orderId)).update();
                if (damaged) db.sql("DELETE FROM order_item_batches WHERE order_item_id IN (SELECT id FROM order_items WHERE order_id = ?)")
                        .param(orderId).update();
                notify.toUser(o.customerId(), "DELIVERY_FAILED", "Delivery attempt failed",
                        "We could not deliver order " + o.orderNo() + ". The shop will contact you.", "ORDER", orderId);
                notify.toOwners("DELIVERY_FAILED", "Delivery failed", o.orderNo() + ": " + r.failureReason(), "ORDER", orderId);
            }
            default -> throw ApiException.badRequest("Unsupported status");
        }
        return getForRetailer(orderId, rid);
    }

    private void delivered(O o, long userId, String role, String remarks) {
        inv.sell(allocations(o.id()), Ref.of("ORDER", o.id()), userId);
        setStatus(o.id(), o.status(), DELIVERED, userId, role, remarks);
        cuts.orderDelivered(o.id(), o.retailerId(), o.orderNo());
        db.sql("UPDATE deliveries SET delivered_at = NOW(3), remarks = ? WHERE order_id = ? AND attempt_no = ?")
                .params(remarks, o.id(), currentAttempt(o.id())).update();
        notify.toUser(o.customerId(), "DELIVERED", "Delivered", "Order " + o.orderNo() + " delivered. Thank you!", "ORDER", o.id());
    }

    /** Runs after the refused delivery was rolled back, so the count stays. */
    @Transactional
    public void countWrongOtp(long orderId) {
        db.sql("UPDATE orders SET otp_failures = otp_failures + 1 WHERE id = ? AND otp_failures < 200").param(orderId).update();
    }

    /** The shop's photo of the eggs at the customer's door. */
    @Transactional
    public OrderDtos.Order deliveryPhoto(long orderId, byte[] photo, AuthUser u) {
        long rid = u.requireRetailer();
        O o = lock(orderId);
        if (o.retailerId() != rid) throw ApiException.notFound("Order");
        if (!OUT.equals(o.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "The photo is taken at delivery");
        photos.save(orderId, PhotoService.Kind.DELIVERY, photo, u.id());
        return getForRetailer(orderId, rid);
    }

    /** The owner closes a delivered order when the customer cannot give the OTP, for example with a dead phone. */
    @Transactional
    public OrderDtos.Order ownerComplete(long orderId, String reason, long userId) {
        O o = lock(orderId);
        if (!OUT.equals(o.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Only an order that is out for delivery can be closed");
        delivered(o, userId, "OWNER", "Without OTP: " + reason);
        notify.toRetailer(o.retailerId(), "ORDER_CLOSED_BY_OWNER", "Order closed by the owner", o.orderNo() + " is marked as delivered.", "ORDER", orderId);
        return get(orderId);
    }

    @Transactional
    public void cannotFulfil(long orderId, String reason, AuthUser u) {
        long rid = u.requireRetailer();
        O o = lock(orderId);
        if (o.retailerId() != rid) throw ApiException.notFound("Order");
        if (!REASSIGNABLE.contains(o.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Order can no longer be handed back");
        history(orderId, o.status(), o.status(), u.id(), "RETAILER", "CANNOT_FULFIL: " + reason);
        notify.toOwners("RETAILER_CANNOT_FULFIL", "Shop cannot fulfil order", o.orderNo() + ": " + reason + ". Please reassign or cancel.", "ORDER", orderId);
    }

    // ------------------------------------------------------------------ cancel / reassign
    @Transactional
    public OrderDtos.Order customerCancel(long orderId, String reason, long customerId) {
        O o = lock(orderId);
        if (o.customerId() != customerId) throw ApiException.notFound("Order");
        if (!customerCancellable(settings.get("customer_cancel_until", PREPARING)).contains(o.status()))
            throw ApiException.conflict("INVALID_STATUS_TRANSITION", "This order can no longer be cancelled");
        cancel(o, reason, customerId, "CUSTOMER");
        return get(orderId);
    }

    /** The shop cancels an order it has not sent out yet. */
    @Transactional
    public OrderDtos.Order retailerCancel(long orderId, OrderDtos.ShopCancelReq r, AuthUser u) {
        long rid = u.requireRetailer();
        O o = lock(orderId);
        if (o.retailerId() != rid) throw ApiException.notFound("Order");
        if (!REASSIGNABLE.contains(o.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "This order can no longer be cancelled");
        String note = r.note() == null ? "" : r.note().trim();
        if (r.reason() == OrderDtos.ShopCancelReason.OTHER && note.isEmpty()) throw ApiException.badRequest("Please write the reason");
        String reason = note.isEmpty() ? r.reason().text : r.reason().text + ": " + note;
        if (!r.reason().eggsSellable) inv.blockReserved(allocations(orderId), Ref.of("ORDER", orderId), reason, u.id());
        else inv.release(allocations(orderId), Ref.of("ORDER", orderId), u.id());
        close(o, reason, u.id(), "RETAILER");
        String shop = db.sql("SELECT shop_name FROM retailers WHERE id = ?").param(rid).query(String.class).single();
        notify.toOwners("SHOP_CANCELLED_ORDER", "Shop cancelled an order", shop + " cancelled " + o.orderNo() + ". " + reason
                + (r.reason().eggsSellable ? "" : ". This stock is blocked in the shop's stock."), "ORDER", orderId);
        return getForRetailer(orderId, rid);
    }

    @Transactional
    public OrderDtos.Order ownerCancel(long orderId, String reason, long userId) {
        O o = lock(orderId);
        if (!OPEN.contains(o.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Order is already closed");
        cancel(o, reason, userId, "OWNER");
        return get(orderId);
    }

    @Transactional
    public void systemCancel(long orderId, String reason) {
        O o = lock(orderId);
        if (OPEN.contains(o.status())) cancel(o, reason, null, "SYSTEM");
    }

    private void cancel(O o, String reason, Long userId, String role) {
        inv.release(allocations(o.id()), Ref.of("ORDER", o.id()), userId);
        close(o, reason, userId, role);
    }

    /** Everything a cancelled order needs apart from its stock. */
    private void close(O o, String reason, Long userId, String role) {
        db.sql("UPDATE orders SET cancel_reason = ? WHERE id = ?").params(reason, o.id()).update();
        setStatus(o.id(), o.status(), CANCELLED, userId, role, reason);
        db.sql("UPDATE retailer_allocations SET status = 'RELEASED', released_at = NOW(3) WHERE order_id = ? AND status = 'ACTIVE'")
                .param(o.id()).update();
        payments.onOrderCancelled(o.id());
        notify.toUser(o.customerId(), "ORDER_CANCELLED", "Order cancelled", "RETAILER".equals(role)
                ? "The shop cancelled order " + o.orderNo() + ". " + reason : "Order " + o.orderNo() + " was cancelled.", "ORDER", o.id());
        if (!"RETAILER".equals(role)) {
            notify.toRetailer(o.retailerId(), "ORDER_CANCELLED", "Order cancelled", o.orderNo() + " was cancelled. Do not deliver.", "ORDER", o.id());
        }
    }

    /** Owner moves an undelivered order to another shop; reservation moves atomically (FR-008, AT-12). */
    @Transactional
    public OrderDtos.Order reassign(long orderId, long newRetailerId, String reason, long userId) {
        O o = lock(orderId);
        if (!REASSIGNABLE.contains(o.status())) throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Only orders not yet out for delivery can be reassigned");
        if (o.retailerId() == newRetailerId) throw ApiException.badRequest("Order is already with this retailer");
        String rs = db.sql("SELECT status FROM retailers WHERE id = ?").param(newRetailerId).query(String.class)
                .optional().orElseThrow(() -> ApiException.notFound("Retailer"));
        if (!"ACTIVE".equals(rs)) throw ApiException.unprocessable("RETAILER_INACTIVE", "Retailer is inactive");

        Map<Long, Integer> need = new TreeMap<>();
        record It(long id, long productId, int eggQty) {}
        List<It> items = db.sql("SELECT id, product_id, egg_qty FROM order_items WHERE order_id = ?").param(orderId).query(It.class).list();
        items.forEach(i -> need.merge(i.productId(), i.eggQty(), Integer::sum));
        if (!inv.lockAndCheck(newRetailerId, need)) throw ApiException.conflict("INSUFFICIENT_STOCK", "Selected retailer does not have enough stock");

        inv.release(allocations(orderId), Ref.of("ORDER", orderId), userId);
        db.sql("DELETE FROM order_item_batches WHERE order_item_id IN (SELECT id FROM order_items WHERE order_id = ?)").param(orderId).update();
        for (It i : items) {
            List<Allocation> al = inv.reserve(newRetailerId, i.productId(), i.eggQty(), Ref.of("ORDER", orderId), userId);
            if (al == null) throw new IllegalStateException("Stock changed under lock");
            saveAllocations(i.id(), al);
        }
        db.sql("UPDATE retailer_allocations SET status = 'RELEASED', released_at = NOW(3) WHERE order_id = ? AND status = 'ACTIVE'").param(orderId).update();
        db.sql("INSERT INTO retailer_allocations (order_id, retailer_id, allocation_type, allocated_by, reason) VALUES (?,?, 'MANUAL', ?, ?)")
                .params(orderId, newRetailerId, userId, reason).update();
        db.sql("UPDATE orders SET retailer_id = ?, status = 'CONFIRMED', accepted_at = NULL, preparing_at = NULL WHERE id = ?")
                .params(newRetailerId, orderId).update();
        db.sql("UPDATE deliveries SET retailer_id = ? WHERE order_id = ? AND delivered_at IS NULL").params(newRetailerId, orderId).update();
        history(orderId, o.status(), CONFIRMED, userId, "OWNER", "REASSIGNED: " + reason);
        notify.toRetailer(o.retailerId(), "ORDER_REASSIGNED", "Order moved", o.orderNo() + " was moved to another shop. Do not deliver.", "ORDER", orderId);
        notify.toRetailer(newRetailerId, "NEW_ORDER", "New order " + o.orderNo(), "Reassigned by owner. ₹" + o.grandTotal(), "ORDER", orderId);
        return get(orderId);
    }

    public List<Map<String, Object>> eligibleForReassign(long orderId) {
        O o = db.sql(O_SQL + " WHERE o.id = ?").param(orderId).query(O.class).optional().orElseThrow(() -> ApiException.notFound("Order"));
        Map<String, Object> snap;
        try { snap = json.readValue(o.snapshot(), Map.class); } catch (Exception e) { snap = Map.of(); }
        double lat = ((Number) snap.getOrDefault("latitude", 0)).doubleValue(), lng = ((Number) snap.getOrDefault("longitude", 0)).doubleValue();
        record It(long productId, int eggQty) {}
        List<It> items = db.sql("SELECT product_id, SUM(egg_qty) AS egg_qty FROM order_items WHERE order_id = ? GROUP BY product_id").param(orderId).query(It.class).list();
        List<Map<String, Object>> out = new ArrayList<>();
        db.sql("SELECT id, shop_name, latitude, longitude FROM retailers WHERE status = 'ACTIVE' AND id <> ?").param(o.retailerId())
                .query(rs -> {
                    long rid = rs.getLong(1);
                    Map<Long, Integer> av = inv.availableByProduct(rid);
                    boolean ok = items.stream().allMatch(i -> av.getOrDefault(i.productId(), 0) >= i.eggQty());
                    out.add(Map.of("retailerId", rid, "shopName", rs.getString(2), "hasStock", ok,
                            "distanceKm", round(Geo.km(lat, lng, rs.getDouble(3), rs.getDouble(4)))));
                });
        out.sort(Comparator.comparing((Map<String, Object> m) -> !(Boolean) m.get("hasStock")).thenComparing(m -> (Double) m.get("distanceKm")));
        return out;
    }

    // ------------------------------------------------------------------ queries
    record O(long id, String orderNo, long customerId, long retailerId, String status, String deliveryCode, int otpFailures, BigDecimal grandTotal, String snapshot) {}

    static final String O_SQL = "SELECT o.id, o.order_no, o.customer_id, o.retailer_id, o.status, o.delivery_code, o.otp_failures, o.grand_total, o.delivery_address_snapshot AS snapshot FROM orders o";

    private O lock(long id) {
        return db.sql(O_SQL + " WHERE o.id = ? FOR UPDATE").param(id).query(O.class).optional().orElseThrow(() -> ApiException.notFound("Order"));
    }

    public OrderDtos.Order get(long id) {
        record H(long id, String orderNo, long customerId, String customerName, String customerMobile, String snapshot, long retailerId,
                 String shopName, String shopMobile, String status, String paymentMethod, String paymentStatus, BigDecimal itemsTotal,
                 BigDecimal deliveryCharge, BigDecimal grandTotal, String deliveryCode, String cancelReason,
                 LocalDateTime confirmedAt, LocalDateTime outForDeliveryAt,
                 double shopLat, double shopLng, double lat, double lng, LocalDateTime deliveredAt, Long deliveryPhotoId,
                 Integer rating, String ratingRemarks, LocalDateTime supportUntil, Long complaintId) {}
        H h = db.sql("""
                SELECT o.id, o.order_no, o.customer_id, u.full_name AS customer_name, u.mobile AS customer_mobile,
                       o.delivery_address_snapshot AS snapshot, o.retailer_id, r.shop_name, r.contact_mobile AS shop_mobile, o.status,
                       o.payment_method, o.payment_status, o.items_total, o.delivery_charge, o.grand_total, o.delivery_code, o.cancel_reason,
                       o.confirmed_at, o.out_for_delivery_at, r.latitude AS shop_lat, r.longitude AS shop_lng,
                       CAST(o.delivery_address_snapshot->>'$.latitude' AS DOUBLE) AS lat,
                       CAST(o.delivery_address_snapshot->>'$.longitude' AS DOUBLE) AS lng, o.delivered_at,
                       (SELECT p.id FROM photos p WHERE p.order_id = o.id AND p.kind = 'DELIVERY') AS delivery_photo_id,
                       f.rating, f.remarks AS rating_remarks,
                       o.delivered_at + INTERVAL :hours HOUR AS support_until, c.id AS complaint_id
                FROM orders o JOIN users u ON u.id = o.customer_id JOIN retailers r ON r.id = o.retailer_id
                LEFT JOIN customer_feedback f ON f.order_id = o.id LEFT JOIN complaints c ON c.order_id = o.id WHERE o.id = :id""")
                .param("hours", ComplaintService.HOURS)
                .param("id", id).query(H.class).optional().orElseThrow(() -> ApiException.notFound("Order"));
        List<OrderDtos.Line> lines = db.sql("""
                SELECT oi.product_id, oi.product_name_snapshot AS product_name, oi.sale_unit, oi.unit_count, oi.egg_qty, oi.unit_price,
                       oi.line_total, p.image_url
                FROM order_items oi JOIN products p ON p.id = oi.product_id WHERE oi.order_id = ? ORDER BY oi.id""").param(id).query(OrderDtos.Line.class).list();
        List<OrderDtos.Event> tl = db.sql("""
                SELECT from_status, to_status, changed_by_role, reason, changed_at FROM order_status_history WHERE order_id = ? ORDER BY id""")
                .param(id).query(OrderDtos.Event.class).list();
        return new OrderDtos.Order(h.id(), h.orderNo(), h.customerId(), h.customerName(), h.customerMobile(), formatAddress(h.snapshot()),
                h.retailerId(), h.shopName(), h.shopMobile(), h.status(), h.paymentMethod(), h.paymentStatus(), h.itemsTotal(),
                h.deliveryCharge(), h.grandTotal(), h.deliveryCode(), h.cancelReason(), h.confirmedAt(),
                times.expectedAt(h.status(), h.confirmedAt(), h.outForDeliveryAt(), Geo.km(h.shopLat(), h.shopLng(), h.lat(), h.lng())),
                h.deliveredAt(), h.deliveryPhotoId(),
                h.rating(), h.ratingRemarks(), h.supportUntil(), h.complaintId(), lines, tl);
    }

    public OrderDtos.Order getForCustomer(long id, long customerId) {
        OrderDtos.Order o = get(id);
        if (o.customerId() != customerId) throw ApiException.notFound("Order");
        return o;
    }

    /** Retailers see contact details only for their own orders, and only while open or for 7 days after closing. */
    public OrderDtos.Order getForRetailer(long id, long retailerId) {
        OrderDtos.Order o = get(id);
        if (o.retailerId() != retailerId) throw ApiException.notFound("Order");
        boolean recent = OPEN.contains(o.status()) || db.sql("SELECT updated_at > NOW(3) - INTERVAL 7 DAY FROM orders WHERE id = ?")
                .param(id).query(Boolean.class).single();
        return recent ? o.forShop(o.customerMobile(), o.deliveryAddress()) : o.forShop(mask(o.customerMobile()), "(hidden)");
    }

    /** {@code status} can also be OPEN: everything that is neither delivered nor cancelled. */
    public List<Map<String, Object>> search(Long customerId, Long retailerId, String status, LocalDate from, LocalDate to,
                                            String pincode, String q, int limit, int offset) {
        return db.sql("""
                SELECT o.id, o.order_no AS orderNo, o.status, o.payment_method AS paymentMethod, o.payment_status AS paymentStatus,
                       o.grand_total AS grandTotal, o.retailer_id AS retailerId, r.shop_name AS shopName,
                       JSON_UNQUOTE(JSON_EXTRACT(o.delivery_address_snapshot, '$.pincode')) AS pincode,
                       (SELECT GROUP_CONCAT(CONCAT(oi.unit_count, ' x ', oi.product_name_snapshot, """ + CatalogService.sizeSql("oi.sale_unit") + """
                       ) ORDER BY oi.id SEPARATOR ', ') FROM order_items oi WHERE oi.order_id = o.id) AS summary,
                       o.confirmed_at AS confirmedAt, o.delivered_at AS deliveredAt
                FROM orders o JOIN retailers r ON r.id = o.retailer_id
                WHERE (:c IS NULL OR o.customer_id = :c) AND (:r IS NULL OR o.retailer_id = :r) AND (:s IS NULL OR o.status = :s OR (:s = 'OPEN' AND o.status NOT IN ('DELIVERED', 'CANCELLED')))
                  AND (:f IS NULL OR o.confirmed_at >= :f) AND (:t IS NULL OR o.confirmed_at < :t)
                  AND (:p IS NULL OR JSON_UNQUOTE(JSON_EXTRACT(o.delivery_address_snapshot, '$.pincode')) = :p)
                  AND (:q IS NULL OR o.order_no LIKE CONCAT('%', :q, '%'))
                ORDER BY o.id DESC LIMIT :l OFFSET :o""")
                .param("c", customerId).param("r", retailerId).param("s", status)
                .param("f", from == null ? null : days.start(from)).param("t", to == null ? null : days.start(to.plusDays(1)))
                .param("p", pincode).param("q", q).param("l", limit).param("o", offset).query().listOfRows();
    }

    // ------------------------------------------------------------------ helpers
    private void requireTransition(String from, String to) {
        if (!RETAILER.getOrDefault(from, Set.of()).contains(to))
            throw ApiException.conflict("INVALID_STATUS_TRANSITION", "Cannot change status from " + from + " to " + to);
    }

    void setStatus(long orderId, String from, String to, Long userId, String role, String reason) {
        String col = TIMESTAMP.get(to);
        db.sql("UPDATE orders SET status = ?" + (col == null ? "" : ", " + col + " = NOW(3)") + " WHERE id = ? AND status = ?")
                .params(to, orderId, from).update();
        history(orderId, from, to, userId, role, reason);
    }

    private void history(long orderId, String from, String to, Long userId, String role, String reason) {
        db.sql("INSERT INTO order_status_history (order_id, from_status, to_status, changed_by, changed_by_role, reason) VALUES (?,?,?,?,?,?)")
                .params(orderId, from, to, userId, role, reason).update();
    }

    List<Allocation> allocations(long orderId) {
        return db.sql("""
                SELECT oib.retailer_inventory_id, oib.batch_id, oi.product_id, oib.qty
                FROM order_item_batches oib JOIN order_items oi ON oi.id = oib.order_item_id WHERE oi.order_id = ?""")
                .param(orderId).query(Allocation.class).list();
    }

    private void saveAllocations(long orderItemId, List<Allocation> al) {
        for (Allocation x : al) {
            db.sql("INSERT INTO order_item_batches (order_item_id, retailer_inventory_id, batch_id, qty) VALUES (?,?,?,?)")
                    .params(orderItemId, x.retailerInventoryId(), x.batchId(), x.qty()).update();
        }
    }

    private int currentAttempt(long orderId) {
        return db.sql("SELECT COALESCE(MAX(attempt_no),1) FROM deliveries WHERE order_id = ?").param(orderId).query(Integer.class).single();
    }

    private int nextAttempt(long orderId) { return currentAttempt(orderId) + 1; }

    private String snapshot(Addr a) {
        try {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("line1", a.addressLine1()); m.put("line2", a.addressLine2()); m.put("landmark", a.landmark());
            m.put("locality", a.locality()); m.put("city", a.city()); m.put("pincode", a.pincode());
            m.put("latitude", a.latitude()); m.put("longitude", a.longitude());
            return json.writeValueAsString(m);
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    @SuppressWarnings("unchecked")
    private String formatAddress(String snap) {
        try {
            Map<String, Object> m = json.readValue(snap, Map.class);
            StringJoiner j = new StringJoiner(", ");
            for (String k : List.of("line1", "line2", "landmark", "locality", "city", "pincode")) {
                Object v = m.get(k);
                if (v != null && !v.toString().isBlank()) j.add(v.toString());
            }
            return j + " [" + m.get("latitude") + "," + m.get("longitude") + "]";
        } catch (Exception e) {
            return snap;
        }
    }

    private static String mask(String mobile) { return mobile == null ? null : "******" + mobile.substring(mobile.length() - 4); }

    private static double round(double v) { return BigDecimal.valueOf(v).setScale(2, RoundingMode.HALF_UP).doubleValue(); }
}
