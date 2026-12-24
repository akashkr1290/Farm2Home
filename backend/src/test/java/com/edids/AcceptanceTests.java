package com.edids;

import com.edids.inventory.InventoryService;
import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MvcResult;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.*;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** Acceptance tests AT-01..AT-16 from SRS Section 16.2. */
class AcceptanceTests extends IntegrationTestBase {

    // every test gets its own place on the map, so shops of other tests are never near
    final double LAT = ThreadLocalRandom.current().nextInt(-6000, 6000) / 100.0, LNG = ThreadLocalRandom.current().nextInt(-17000, 17000) / 100.0;

    @Autowired InventoryService inventory;

    @Test
    void at01_dispatchToThreeRetailers() throws Exception {
        String pin = pincode();
        long p = product("White", 7);
        long b = batch(p, 2000, LocalDate.now().plusDays(10));
        long a = retailer(pin, LAT, LNG), bb = retailer(pin, LAT, LNG), c = retailer(pin, LAT, LNG);
        stockShop(a, p, 500);
        stockShop(bb, p, 700);
        stockShop(c, p, 800);
        JsonNode farm = get("/api/v1/admin/batches/" + b, ownerToken, 200);
        assertThat(farm.get("farmOnHand").asInt()).isZero();
        assertThat(farm.get("farmInTransit").asInt()).isZero();
        assertThat(available(a, p)).isEqualTo(500);
        assertThat(available(bb, p)).isEqualTo(700);
        assertThat(available(c, p)).isEqualTo(800);
        int txns = db.sql("SELECT COUNT(*) FROM stock_transactions WHERE batch_id = ? AND txn_type IN ('DISPATCH_OUT','RECEIPT_IN')")
                .param(b).query(Integer.class).single();
        assertThat(txns).isEqualTo(6);
    }

    @Test
    void at02_sequentialOrdersRejectWhenShort() throws Exception {
        String pin = pincode();
        long p = product("Brown", 6);
        batch(p, 500, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 500);
        Customer c = customer(pin, LAT + 0.001, LNG);
        assertThat(order(c, p, 100, "COD").getResponse().getStatus()).isEqualTo(201);
        assertThat(order(c, p, 150, "COD").getResponse().getStatus()).isEqualTo(201);
        assertThat(available(r, p)).isEqualTo(250);
        MvcResult third = order(c, p, 300, "COD");
        assertThat(third.getResponse().getStatus()).isEqualTo(409);
        assertThat(third.getResponse().getContentAsString()).contains("INSUFFICIENT_STOCK");
        assertThat(available(r, p)).isEqualTo(250);
    }

    @Test
    void at03_concurrentOrdersNeverOversell() throws Exception {
        String pin = pincode();
        long p = product("Desi", 10);
        batch(p, 500, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 500);
        List<Customer> cs = new ArrayList<>();
        for (int i = 0; i < 50; i++) cs.add(customer(pin, LAT, LNG));
        ExecutorService pool = Executors.newFixedThreadPool(16);
        CountDownLatch go = new CountDownLatch(1);
        List<Future<Integer>> fs = new ArrayList<>();
        for (Customer c : cs) fs.add(pool.submit(() -> { go.await(); return order(c, p, 20, "COD").getResponse().getStatus(); }));
        go.countDown();
        int ok = 0, rejected = 0;
        for (Future<Integer> f : fs) {
            int s = f.get(60, TimeUnit.SECONDS);
            if (s == 201) ok++; else if (s == 409) rejected++;
        }
        pool.shutdown();
        assertThat(ok).isEqualTo(25);
        assertThat(rejected).isEqualTo(25);
        assertThat(available(r, p)).isZero();
        int negatives = db.sql("SELECT COUNT(*) FROM retailer_inventory WHERE reserved_qty + blocked_qty > on_hand_qty").query(Integer.class).single();
        assertThat(negatives).isZero();
    }

    @Test
    void at04_idempotentDoubleTap() throws Exception {
        String pin = pincode();
        long p = product("Idem", 6);
        batch(p, 100, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 100);
        Customer c = customer(pin, LAT, LNG);
        String key = UUID.randomUUID().toString();
        String body = """
                {"addressId":%d,"paymentMethod":"COD","items":[{"productId":%d,"unitCount":10}]}""".formatted(c.addressId(), p);
        for (int i = 0; i < 2; i++) {
            mvc.perform(post("/api/v1/customer/orders").header("Authorization", "Bearer " + c.token()).header("Idempotency-Key", key)
                    .contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
        }
        int orders = db.sql("SELECT COUNT(*) FROM orders WHERE customer_id = ?").param(c.id()).query(Integer.class).single();
        assertThat(orders).isEqualTo(1);
        assertThat(available(r, p)).isEqualTo(90);
    }

    @Test
    void at05_at06_paymentFailureKeepsOrderAndWebhookIsIdempotent() throws Exception {
        String pin = pincode();
        long p = product("Online", 10);
        batch(p, 100, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 100);
        Customer c = customer(pin, LAT, LNG);
        JsonNode o = om.readTree(order(c, p, 10, "ONLINE").getResponse().getContentAsString());
        long orderId = o.get("id").asLong();
        assertThat(o.get("status").asText()).isEqualTo("CONFIRMED");
        String u = UUID.randomUUID().toString().substring(0, 8);
        // simulate a checkout started earlier
        db.sql("INSERT INTO payments (order_id, method, amount, status, gateway_order_id) VALUES (?, 'ONLINE', 100.00, 'PENDING', ?)")
                .params(orderId, "order_T1" + u).update();
        webhook("evt_fail_" + u, """
                {"event":"payment.failed","payload":{"payment":{"entity":{"id":"pay_F1%s","order_id":"order_T1%s","error_description":"declined"}}}}""".formatted(u, u));
        JsonNode after = get("/api/v1/customer/orders/" + orderId, c.token(), 200);
        assertThat(after.get("status").asText()).isEqualTo("CONFIRMED");
        assertThat(after.get("paymentStatus").asText()).isEqualTo("FAILED");

        db.sql("INSERT INTO payments (order_id, method, amount, status, gateway_order_id) VALUES (?, 'ONLINE', 100.00, 'PENDING', ?)")
                .params(orderId, "order_T2" + u).update();
        String captured = """
                {"event":"payment.captured","payload":{"payment":{"entity":{"id":"pay_OK%s","order_id":"order_T2%s"}}}}""".formatted(u, u);
        webhook("evt_ok_" + u, captured);
        webhook("evt_ok_" + u, captured);
        assertThat(get("/api/v1/customer/orders/" + orderId, c.token(), 200).get("paymentStatus").asText()).isEqualTo("PAID");
        int paid = db.sql("SELECT COUNT(*) FROM payments WHERE order_id = ? AND status = 'PAID'").param(orderId).query(Integer.class).single();
        assertThat(paid).isEqualTo(1);
    }

    @Test
    void at07_customerCancelReleasesStock() throws Exception {
        String pin = pincode();
        long p = product("Cancel", 6);
        batch(p, 100, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 100);
        Customer c = customer(pin, LAT, LNG);
        long orderId = om.readTree(order(c, p, 30, "COD").getResponse().getContentAsString()).get("id").asLong();
        assertThat(available(r, p)).isEqualTo(70);
        JsonNode o = json(post("/api/v1/customer/orders/" + orderId + "/cancel"), c.token(), "{\"reason\":\"changed mind\"}", 200);
        assertThat(o.get("status").asText()).isEqualTo("CANCELLED");
        assertThat(o.get("paymentStatus").asText()).isEqualTo("CANCELLED");
        assertThat(available(r, p)).isEqualTo(100);
    }

    @Test
    void at08_retailerCannotSeeOtherRetailersOrder() throws Exception {
        String pin = pincode();
        long p = product("Iso", 6);
        batch(p, 100, LocalDate.now().plusDays(10));
        long a = retailer(pin, LAT, LNG);
        long b = retailer(pincode(), LAT + 1, LNG);
        stockShop(a, p, 100);
        Customer c = customer(pin, LAT, LNG);
        long orderId = om.readTree(order(c, p, 10, "COD").getResponse().getContentAsString()).get("id").asLong();
        long bUser = user("RETAILER", mobile(), b);
        String bt = token(bUser, "RETAILER", b);
        get("/api/v1/retailer/orders/" + orderId, bt, 404);
        json(post("/api/v1/retailer/orders/" + orderId + "/accept"), bt, null, 404);
        get("/api/v1/admin/inventory/farm", bt, 403);
        get("/api/v1/retailer/orders", c.token(), 403);
    }

    @Test
    void at09_expiredBatchIsBlockedAndHidden() throws Exception {
        String pin = pincode();
        long p = product("Exp", 6);
        long b = batch(p, 100, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 60);
        db.sql("UPDATE egg_batches SET best_before_date = CURDATE() WHERE id = ?").param(b).update();
        new org.springframework.transaction.support.TransactionTemplate(txm).executeWithoutResult(s -> inventory.expireDueBatches());
        assertThat(db.sql("SELECT status FROM egg_batches WHERE id = ?").param(b).query(String.class).single()).isEqualTo("EXPIRED");
        assertThat(available(r, p)).isZero();
        Customer c = customer(pin, LAT, LNG);
        JsonNode av = get("/api/v1/customer/availability?addressId=" + c.addressId(), c.token(), 200);
        for (JsonNode prod : av.get("products")) if (prod.get("productId").asLong() == p) assertThat(prod.get("availableUnits").asInt()).isZero();
        assertThat(order(c, p, 10, "COD").getResponse().getStatus()).isEqualTo(409);
    }

    @Autowired org.springframework.transaction.PlatformTransactionManager txm;

    @Test
    void at10_fefoReservesEarliestExpiryFirst() throws Exception {
        String pin = pincode();
        long p = product("Fefo", 6);
        long late = batch(p, 50, LocalDate.now().plusDays(8));
        long early = batch(p, 50, LocalDate.now().plusDays(3));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 100);
        Customer c = customer(pin, LAT, LNG);
        order(c, p, 30, "COD");
        int fromEarly = db.sql("SELECT reserved_qty FROM retailer_inventory WHERE retailer_id = ? AND batch_id = ?").params(r, early).query(Integer.class).single();
        int fromLate = db.sql("SELECT reserved_qty FROM retailer_inventory WHERE retailer_id = ? AND batch_id = ?").params(r, late).query(Integer.class).single();
        assertThat(fromEarly).isEqualTo(30);
        assertThat(fromLate).isZero();
    }

    @Test
    void at11_partialReceipt() throws Exception {
        String pin = pincode();
        long p = product("Partial", 6);
        batch(p, 500, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        JsonNode d = json(post("/api/v1/admin/dispatches"), ownerToken,
                "{\"retailerId\":%d,\"lines\":[{\"productId\":%d,\"qty\":500}]}".formatted(r, p), 201);
        long itemId = d.get("items").get(0).get("id").asLong();
        long ru = user("RETAILER", mobile(), r);
        String rt = token(ru, "RETAILER", r);
        // inconsistent numbers are rejected
        json(post("/api/v1/retailer/dispatches/" + d.get("id").asLong() + "/receive"), rt,
                "{\"items\":[{\"itemId\":%d,\"receivedQty\":480}]}".formatted(itemId), 400);
        JsonNode res = json(post("/api/v1/retailer/dispatches/" + d.get("id").asLong() + "/receive"), rt,
                "{\"items\":[{\"itemId\":%d,\"receivedQty\":480,\"damagedQty\":20}]}".formatted(itemId), 200);
        assertThat(res.get("status").asText()).isEqualTo("PARTIALLY_RECEIVED");
        assertThat(available(r, p)).isEqualTo(480);
        int ownerAlerts = db.sql("SELECT COUNT(*) FROM notifications WHERE user_id = ? AND type = 'DISPATCH_DISCREPANCY'").param(ownerId).query(Integer.class).single();
        assertThat(ownerAlerts).isEqualTo(1);
    }

    @Test
    void at12_reassignMovesReservation() throws Exception {
        String pin = pincode();
        long p = product("Move", 6);
        batch(p, 200, LocalDate.now().plusDays(10));
        long a = retailer(pin, LAT, LNG);
        long b = retailer(pin, LAT + 0.01, LNG);
        stockShop(a, p, 100);
        stockShop(b, p, 100);
        Customer c = customer(pin, LAT, LNG);
        long orderId = om.readTree(order(c, p, 40, "COD").getResponse().getContentAsString()).get("id").asLong();
        assertThat(available(a, p)).isEqualTo(60);
        JsonNode o = json(post("/api/v1/admin/orders/" + orderId + "/reassign"), ownerToken,
                "{\"retailerId\":%d,\"reason\":\"shop busy\"}".formatted(b), 200);
        assertThat(o.get("retailerId").asLong()).isEqualTo(b);
        assertThat(available(a, p)).isEqualTo(100);
        assertThat(available(b, p)).isEqualTo(60);
        int allocs = db.sql("SELECT COUNT(*) FROM retailer_allocations WHERE order_id = ?").param(orderId).query(Integer.class).single();
        assertThat(allocs).isEqualTo(2);
    }

    @Test
    void at13_at15_deliveryFlowCodAndInvalidTransition() throws Exception {
        String pin = pincode();
        long p = product("Deliver", 6);
        batch(p, 100, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 100);
        Customer c = customer(pin, LAT, LNG);
        JsonNode placed = om.readTree(order(c, p, 10, "COD").getResponse().getContentAsString());
        long orderId = placed.get("id").asLong();
        String code = placed.get("deliveryCode").asText();
        String rt = token(user("RETAILER", mobile(), r), "RETAILER", r);
        json(post("/api/v1/retailer/orders/" + orderId + "/status"), rt, "{\"status\":\"DELIVERED\"}", 409); // AT-15
        json(post("/api/v1/retailer/orders/" + orderId + "/accept"), rt, null, 200);
        json(post("/api/v1/retailer/orders/" + orderId + "/status"), rt, "{\"status\":\"PREPARING\"}", 200);
        json(post("/api/v1/retailer/orders/" + orderId + "/status"), rt, "{\"status\":\"OUT_FOR_DELIVERY\"}", 200);
        upload("/api/v1/retailer/orders/" + orderId + "/delivery-photo", rt, JPEG);
        json(post("/api/v1/retailer/orders/" + orderId + "/status"), rt, "{\"status\":\"DELIVERED\",\"deliveryCode\":\"%s\"}".formatted(code), 200);
        json(post("/api/v1/retailer/orders/" + orderId + "/cod-collection"), rt, "{\"amount\":1.00}", 422);
        JsonNode o = json(post("/api/v1/retailer/orders/" + orderId + "/cod-collection"), rt, "{\"amount\":80.00}", 200);
        assertThat(o.get("paymentStatus").asText()).isEqualTo("PAID");
        int onHand = db.sql("SELECT SUM(on_hand_qty) FROM retailer_inventory WHERE retailer_id = ?").param(r).query(Integer.class).single();
        assertThat(onHand).isEqualTo(90);
        int history = db.sql("SELECT COUNT(*) FROM order_status_history WHERE order_id = ?").param(orderId).query(Integer.class).single();
        assertThat(history).isEqualTo(5);
    }

    @Test
    void at14_notServiceable() throws Exception {
        long p = product("Far", 6);
        Customer c = customer(pincode(), LAT, LNG);
        MvcResult res = order(c, p, 10, "COD");
        assertThat(res.getResponse().getStatus()).isEqualTo(422);
        assertThat(res.getResponse().getContentAsString()).contains("NOT_SERVICEABLE");
        int rej = db.sql("SELECT COUNT(*) FROM order_rejections WHERE customer_id = ?").param(c.id()).query(Integer.class).single();
        assertThat(rej).isEqualTo(1);
    }

    @Test
    void at16_failedDeliveryThenCancelReleasesStock() throws Exception {
        String pin = pincode();
        long p = product("Fail", 6);
        batch(p, 100, LocalDate.now().plusDays(10));
        long r = retailer(pin, LAT, LNG);
        stockShop(r, p, 100);
        Customer c = customer(pin, LAT, LNG);
        long orderId = om.readTree(order(c, p, 10, "COD").getResponse().getContentAsString()).get("id").asLong();
        String rt = token(user("RETAILER", mobile(), r), "RETAILER", r);
        json(post("/api/v1/retailer/orders/" + orderId + "/accept"), rt, null, 200);
        json(post("/api/v1/retailer/orders/" + orderId + "/status"), rt, "{\"status\":\"PREPARING\"}", 200);
        json(post("/api/v1/retailer/orders/" + orderId + "/status"), rt, "{\"status\":\"OUT_FOR_DELIVERY\"}", 200);
        json(post("/api/v1/retailer/orders/" + orderId + "/status"), rt,
                "{\"status\":\"DELIVERY_FAILED\",\"failureReason\":\"CUSTOMER_UNAVAILABLE\"}", 200);
        assertThat(available(r, p)).isEqualTo(90); // held for a re-attempt
        json(post("/api/v1/admin/orders/" + orderId + "/cancel"), ownerToken, "{\"reason\":\"not reachable\"}", 200);
        assertThat(available(r, p)).isEqualTo(100);
    }

    @Test
    void ledgerMatchesInventory() throws Exception {
        at02_sequentialOrdersRejectWhenShort();
        // every retailer row's on-hand equals the sum of its ledger movements
        int mismatches = db.sql("""
                SELECT COUNT(*) FROM retailer_inventory ri WHERE ri.on_hand_qty <> (
                  SELECT COALESCE(SUM(CASE WHEN st.txn_type IN ('RECEIPT_IN','ADJUSTMENT_PLUS','SALE_RETURN') THEN st.qty
                                           WHEN st.txn_type IN ('SALE','WASTAGE','WRITE_OFF','ADJUSTMENT_MINUS') THEN -st.qty ELSE 0 END),0)
                  FROM stock_transactions st WHERE st.location_type = 'RETAILER' AND st.retailer_id = ri.retailer_id AND st.batch_id = ri.batch_id)""")
                .query(Integer.class).single();
        assertThat(mismatches).isZero();
    }

    private void webhook(String eventId, String body) throws Exception {
        Mac mac = Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec("whsecret".getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
        String sig = HexFormat.of().formatHex(mac.doFinal(body.getBytes(StandardCharsets.UTF_8)));
        int s = mvc.perform(post("/api/v1/webhooks/razorpay").header("X-Razorpay-Signature", sig).header("X-Razorpay-Event-Id", eventId)
                .contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse().getStatus();
        assertThat(s).isEqualTo(200);
    }
}
