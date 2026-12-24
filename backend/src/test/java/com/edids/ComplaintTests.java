package com.edids;

import com.edids.photo.PhotoService;
import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

class ComplaintTests extends IntegrationTestBase {
    @Autowired private PhotoService photos;
    private long product, shop, orderId;
    private String shopToken, orderUrl;
    private Customer customer;

    @BeforeEach
    void deliveredOrder() throws Exception {
        String pin = pincode();
        double lat = 26 + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40);
        product = product("Checked", 6);
        batch(product, 100, LocalDate.now().plusDays(10));
        shop = retailer(pin, lat, 88.5);
        stockShop(shop, product, 100);
        shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        customer = customer(pin, lat, 88.5);
        JsonNode o = om.readTree(order(customer, product, 10, "COD").getResponse().getContentAsString());
        orderId = o.get("id").asLong();
        orderUrl = "/api/v1/customer/orders/" + orderId;
        assertThat(upload(orderUrl + "/complaint-photo", customer.token(), JPEG)).isEqualTo(409); // not delivered yet
        deliver(shopToken, orderId, o.get("deliveryCode").asText());
    }

    private JsonNode complain(int eggs, int expect) throws Exception {
        return json(post(orderUrl + "/complaint"), customer.token(),
                "{\"productId\":%d,\"problem\":\"BROKEN\",\"eggQty\":%d,\"description\":\"2 broken\"}".formatted(product, eggs), expect);
    }

    private JsonNode decide(long id, String decision, String note, int expect) throws Exception {
        return json(post("/api/v1/admin/complaints/" + id + "/decide"), ownerToken,
                "{\"decision\":\"%s\",\"note\":\"%s\"}".formatted(decision, note), expect);
    }

    private int onHand() {
        return db.sql("SELECT SUM(on_hand_qty) FROM retailer_inventory WHERE retailer_id = ?").param(shop).query(Integer.class).single();
    }

    @Test
    void newEggsAfterTheOwnersDecision() throws Exception {
        assertThat(complain(2, 422).get("code").asText()).isEqualTo("PHOTO_REQUIRED");
        assertThat(upload(orderUrl + "/complaint-photo", customer.token(), JPEG)).isEqualTo(204);
        complain(11, 400);
        long id = complain(2, 201).get("id").asLong();
        complain(2, 409);
        String shopUrl = "/api/v1/retailer/complaints/" + id;
        json(post(shopUrl + "/reply"), shopToken, "{\"text\":\"Checked at delivery\"}", 200);
        json(post(shopUrl + "/settle"), shopToken, null, 409);
        json(post("/api/v1/admin/complaints/" + id + "/decide"), shopToken, "{\"decision\":\"REJECT\",\"note\":\"x\"}", 403);

        JsonNode c = get("/api/v1/admin/complaints/" + id, ownerToken, 200);
        assertThat(c.get("refundAmount").asDouble()).isEqualTo(12.0);
        assertThat(c.get("customerOrders").asInt()).isEqualTo(1);
        assertThat(c.get("shopReply").asText()).isEqualTo("Checked at delivery");
        assertThat(c.has("photoId") && c.has("deliveryPhotoId")).isTrue();

        decide(id, "REJECT", "", 400);
        decide(id, "NEW_EGGS", "", 200);
        decide(id, "MONEY_BACK", "", 409);
        assertThat(onHand()).isEqualTo(90);
        json(post(shopUrl + "/settle"), shopToken, null, 200);
        json(post(shopUrl + "/settle"), shopToken, null, 409);
        assertThat(onHand()).isEqualTo(88);
        assertThat(get("/api/v1/customer/complaints", customer.token(), 200).get(0).get("status").asText()).isEqualTo("SOLVED");
    }

    @Test
    void supportClosesAfterTwoHours() throws Exception {
        db.sql("UPDATE orders SET delivered_at = NOW(3) - INTERVAL 121 MINUTE WHERE id = ?").param(orderId).update();
        assertThat(upload(orderUrl + "/complaint-photo", customer.token(), JPEG)).isEqualTo(409);
        assertThat(complain(2, 409).get("code").asText()).isEqualTo("SUPPORT_CLOSED");
    }

    @Test
    void photosOfAnOpenComplaintAreKept() throws Exception {
        upload(orderUrl + "/complaint-photo", customer.token(), JPEG);
        long id = complain(2, 201).get("id").asLong();
        db.sql("UPDATE photos SET created_at = NOW(3) - INTERVAL 40 DAY WHERE order_id = ?").param(orderId).update();
        photos.cleanup();
        assertThat(photos.find(orderId, PhotoService.Kind.COMPLAINT)).isPresent();
        decide(id, "MONEY_BACK", "Sorry", 200);
        photos.cleanup();
        assertThat(photos.find(orderId, PhotoService.Kind.COMPLAINT)).isEmpty();
        assertThat(get("/api/v1/customer/complaints", customer.token(), 200).get(0).get("ownerNote").asText()).isEqualTo("Sorry");
    }
}
