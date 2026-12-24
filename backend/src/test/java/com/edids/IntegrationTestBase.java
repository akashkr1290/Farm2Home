package com.edids;

import com.edids.security.AuthUser;
import com.edids.security.JwtService;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.testcontainers.containers.MySQLContainer;

import java.time.LocalDate;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

@SpringBootTest
@AutoConfigureMockMvc
public abstract class IntegrationTestBase {

    /** Uses TEST_DB_URL (an existing MySQL 8) when set, otherwise starts MySQL with Testcontainers. */
    static final String EXTERNAL_DB = System.getenv("TEST_DB_URL");
    static final MySQLContainer<?> MYSQL = EXTERNAL_DB != null ? null : new MySQLContainer<>("mysql:8.4").withDatabaseName("edids");

    static { if (MYSQL != null) MYSQL.start(); }

    @DynamicPropertySource
    static void props(DynamicPropertyRegistry r) {
        if (MYSQL != null) {
            r.add("spring.datasource.url", MYSQL::getJdbcUrl);
            r.add("spring.datasource.username", MYSQL::getUsername);
            r.add("spring.datasource.password", MYSQL::getPassword);
        } else {
            r.add("spring.datasource.url", () -> EXTERNAL_DB);
            r.add("spring.datasource.username", () -> System.getenv().getOrDefault("TEST_DB_USER", "root"));
            r.add("spring.datasource.password", () -> System.getenv().getOrDefault("TEST_DB_PASSWORD", "test"));
        }
        r.add("edids.jwt.secret", () -> "test-secret-test-secret-test-secret-1234");
        r.add("edids.razorpay.key-id", () -> "rzp_test_x");
        r.add("edids.razorpay.key-secret", () -> "secret");
        r.add("edids.razorpay.webhook-secret", () -> "whsecret");
        r.add("edids.razorpay.base-url", () -> "http://127.0.0.1:9/none");
        r.add("spring.task.scheduling.pool.size", () -> "1");
        r.add("edids.jobs.expiry-cron", () -> "-");
        r.add("edids.photos.dir", () -> "target/photos");
    }

    @Autowired protected MockMvc mvc;
    @Autowired protected JdbcClient db;
    @Autowired protected JwtService jwt;
    @Autowired protected ObjectMapper om;

    private static final AtomicInteger SEQ = new AtomicInteger(java.util.concurrent.ThreadLocalRandom.current().nextInt(1, 300_000));

    protected String ownerToken;
    protected long ownerId;

    @BeforeEach
    void baseSetup() {
        // a fresh owner per test
        ownerId = user("OWNER", mobile(), null);
        ownerToken = token(ownerId, "OWNER", null);
        db.sql("UPDATE settings SET value = '500' WHERE setting_key = 'max_units_per_item'").update();
    }

    protected static String mobile() { return "9" + String.format("%09d", java.util.concurrent.ThreadLocalRandom.current().nextLong(1_000_000_000L)); }

    protected static String pincode() { return String.format("%06d", 400000 + SEQ.incrementAndGet()); }

    protected long user(String role, String mobile, Long retailerId) {
        var kh = new GeneratedKeyHolder();
        db.sql("INSERT INTO users (role, full_name, mobile, retailer_id) VALUES (?,?,?,?)")
                .params(role, role + " " + mobile, mobile, retailerId).update(kh);
        return kh.getKey().longValue();
    }

    protected String token(long id, String role, Long retailerId) { return jwt.issueAccess(new AuthUser(id, role, retailerId)); }

    protected long product(String name, int price) throws Exception {
        String body = """
                {"name":"%s","saleUnit":"PIECE","price":%d}""".formatted(name + "-" + SEQ.incrementAndGet(), price);
        return json(post("/api/v1/admin/products"), ownerToken, body, 201).get("id").asLong();
    }

    protected long batch(long productId, int qty, LocalDate bestBefore) throws Exception {
        String body = """
                {"productId":%d,"quantity":%d,"collectionDate":"%s","bestBeforeDate":"%s"}"""
                .formatted(productId, qty, LocalDate.now().minusDays(1), bestBefore);
        return json(post("/api/v1/admin/batches"), ownerToken, body, 201).get("id").asLong();
    }

    protected long retailer(String pincode, double lat, double lng) throws Exception {
        String body = """
                {"shopName":"Shop %s","contactPerson":"R","contactMobile":"%s","address":"Main road","pincode":"%s",
                 "latitude":%s,"longitude":%s,"serviceRadiusKm":5,"openingTime":"00:00:00","closingTime":"23:59:59"}"""
                .formatted(SEQ.incrementAndGet(), mobile(), pincode, lat, lng);
        return json(post("/api/v1/admin/retailers"), ownerToken, body, 201).get("id").asLong();
    }

    /** Dispatch and fully receive stock at a retailer. */
    protected void stockShop(long retailerId, long productId, int qty) throws Exception {
        String body = """
                {"retailerId":%d,"lines":[{"productId":%d,"qty":%d}]}""".formatted(retailerId, productId, qty);
        JsonNode d = json(post("/api/v1/admin/dispatches"), ownerToken, body, 201);
        long rUser = user("RETAILER", mobile(), retailerId);
        StringBuilder items = new StringBuilder();
        for (JsonNode i : d.get("items")) {
            if (!items.isEmpty()) items.append(',');
            items.append("{\"itemId\":%d,\"receivedQty\":%d}".formatted(i.get("id").asLong(), i.get("dispatchedQty").asInt()));
        }
        json(post("/api/v1/retailer/dispatches/" + d.get("id").asLong() + "/receive"), token(rUser, "RETAILER", retailerId),
                "{\"items\":[" + items + "]}", 200);
    }

    protected record Customer(long id, String token, long addressId) {}

    protected Customer customer(String pincode, double lat, double lng) throws Exception {
        long id = user("CUSTOMER", mobile(), null);
        String t = token(id, "CUSTOMER", null);
        String body = """
                {"addressLine1":"House 1","city":"Town","pincode":"%s","latitude":%s,"longitude":%s}""".formatted(pincode, lat, lng);
        long addr = json(post("/api/v1/customer/addresses"), t, body, 201).get("id").asLong();
        return new Customer(id, t, addr);
    }

    protected MvcResult order(Customer c, long productId, int units, String method) throws Exception {
        String body = """
                {"addressId":%d,"paymentMethod":"%s","items":[{"productId":%d,"unitCount":%d}]}""".formatted(c.addressId(), method, productId, units);
        return mvc.perform(post("/api/v1/customer/orders").header("Authorization", "Bearer " + c.token())
                .header("Idempotency-Key", UUID.randomUUID().toString())
                .contentType(MediaType.APPLICATION_JSON).content(body)).andReturn();
    }

    protected static final byte[] JPEG = {(byte) 0xFF, (byte) 0xD8, (byte) 0xFF, (byte) 0xE0, 1, 2, 3, 4};

    protected int upload(String url, String token, byte[] photo) throws Exception {
        return mvc.perform(post(url).header("Authorization", "Bearer " + token).contentType(MediaType.IMAGE_JPEG).content(photo))
                .andReturn().getResponse().getStatus();
    }

    protected JsonNode shopStatus(String shopToken, long orderId, String status, String code, int expect) throws Exception {
        String extra = code == null ? "" : ",\"deliveryCode\":\"" + code + "\"";
        return json(post("/api/v1/retailer/orders/" + orderId + "/status"), shopToken, "{\"status\":\"" + status + "\"" + extra + "}", expect);
    }

    /** Takes a new order all the way to the customer's door, and with a code to "delivered". */
    protected void deliver(String shopToken, long orderId, String code) throws Exception {
        json(post("/api/v1/retailer/orders/" + orderId + "/accept"), shopToken, null, 200);
        shopStatus(shopToken, orderId, "PREPARING", null, 200);
        shopStatus(shopToken, orderId, "OUT_FOR_DELIVERY", null, 200);
        if (code == null) return;
        upload("/api/v1/retailer/orders/" + orderId + "/delivery-photo", shopToken, JPEG);
        shopStatus(shopToken, orderId, "DELIVERED", code, 200);
    }

    protected int available(long retailerId, long productId) {
        return db.sql("SELECT COALESCE(SUM(on_hand_qty - reserved_qty - blocked_qty),0) FROM retailer_inventory WHERE retailer_id = ? AND product_id = ?")
                .params(retailerId, productId).query(Integer.class).single();
    }

    protected JsonNode json(MockHttpServletRequestBuilder req, String token, String body, int expectStatus) throws Exception {
        if (token != null) req.header("Authorization", "Bearer " + token);
        if (body != null) req.contentType(MediaType.APPLICATION_JSON).content(body);
        MvcResult r = mvc.perform(req).andReturn();
        String s = r.getResponse().getContentAsString();
        if (r.getResponse().getStatus() != expectStatus) {
            throw new AssertionError("Expected " + expectStatus + " got " + r.getResponse().getStatus() + ": " + s);
        }
        return s.isBlank() ? om.createObjectNode() : om.readTree(s);
    }

    protected JsonNode get(String url, String token, int status) throws Exception { return json(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get(url), token, null, status); }
}
