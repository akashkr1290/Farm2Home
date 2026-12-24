package com.edids;

import com.edids.photo.PhotoService;
import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;

import java.nio.file.*;
import java.time.Instant;
import java.nio.file.attribute.FileTime;
import java.time.LocalDate;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** An order closes only with the shop's photo and the customer's OTP. */
class DeliveryProofTests extends IntegrationTestBase {
    @Autowired private PhotoService photos;
    private long product, shop, orderId;
    private String shopToken, code, photoUrl;
    private Customer customer;

    @BeforeEach
    void order() throws Exception {
        String pin = pincode();
        double lat = 24.88 + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40);
        product = product("Proof", 6);
        batch(product, 100, LocalDate.now().plusDays(10));
        shop = retailer(pin, lat, 86.5);
        stockShop(shop, product, 100);
        shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        customer = customer(pin, lat, 86.5);
        JsonNode o = om.readTree(order(customer, product, 10, "COD").getResponse().getContentAsString());
        orderId = o.get("id").asLong();
        code = o.get("deliveryCode").asText();
        photoUrl = "/api/v1/retailer/orders/" + orderId + "/delivery-photo";
    }

    private int photoStatus(long id, String token) throws Exception {
        return mvc.perform(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get("/api/v1/photos/" + id)
                .header("Authorization", "Bearer " + token)).andReturn().getResponse().getStatus();
    }

    private String wrongCode() { return code.equals("1111") ? "2222" : "1111"; }

    @Test
    void photoAndOtpAreBothNeeded() throws Exception {
        assertThat(upload(photoUrl, shopToken, JPEG)).isEqualTo(409); // not on the way yet
        deliver(shopToken, orderId, null);
        assertThat(shopStatus(shopToken, orderId, "DELIVERED", code, 422).get("code").asText()).isEqualTo("DELIVERY_PHOTO_REQUIRED");
        assertThat(upload(photoUrl, shopToken, "<html>".getBytes())).isEqualTo(400);
        assertThat(upload(photoUrl, shopToken, JPEG)).isEqualTo(200);
        assertThat(shopStatus(shopToken, orderId, "DELIVERED", null, 422).get("code").asText()).isEqualTo("DELIVERY_CODE_REQUIRED");
        shopStatus(shopToken, orderId, "DELIVERED", wrongCode(), 422);
        JsonNode o = shopStatus(shopToken, orderId, "DELIVERED", code, 200);
        long photo = o.get("deliveryPhotoId").asLong();

        assertThat(photoStatus(photo, ownerToken)).isEqualTo(200);
        assertThat(photoStatus(photo, customer.token())).isEqualTo(200);
        get("/api/v1/photos/" + photo, customer(pincode(), 10, 70).token(), 404);
        get("/api/v1/photos/" + photo, null, 401);
    }

    @Test
    void theOtpCannotBeGuessedAndTheOwnerCanCloseTheOrder() throws Exception {
        deliver(shopToken, orderId, null);
        upload(photoUrl, shopToken, JPEG);
        for (int i = 0; i < 5; i++) shopStatus(shopToken, orderId, "DELIVERED", wrongCode(), 422);
        assertThat(shopStatus(shopToken, orderId, "DELIVERED", code, 422).get("code").asText()).isEqualTo("DELIVERY_CODE_LOCKED");
        json(post("/api/v1/admin/orders/" + orderId + "/complete"), shopToken, "{\"reason\":\"x\"}", 403);
        json(post("/api/v1/admin/orders/" + orderId + "/complete"), ownerToken, "{\"reason\":\"Phone was off\"}", 200);
        assertThat(get("/api/v1/customer/orders/" + orderId, customer.token(), 200).get("status").asText()).isEqualTo("DELIVERED");
        assertThat(db.sql("SELECT SUM(on_hand_qty) FROM retailer_inventory WHERE retailer_id = ?").param(shop).query(Integer.class).single()).isEqualTo(90);
    }

    @Test
    void photosAreDeletedAfterAMonth() throws Exception {
        deliver(shopToken, orderId, code);
        long id = photos.find(orderId, PhotoService.Kind.DELIVERY).orElseThrow();
        Path file = Path.of("target/photos", db.sql("SELECT file_name FROM photos WHERE id = ?").param(id).query(String.class).single());
        Files.setLastModifiedTime(file, FileTime.from(Instant.now().minusSeconds(7200)));
        photos.cleanup();
        assertThat(file).exists();
        db.sql("UPDATE photos SET created_at = NOW(3) - INTERVAL 31 DAY WHERE id = ?").param(id).update();
        photos.cleanup();
        assertThat(file).doesNotExist();
        assertThat(get("/api/v1/customer/orders/" + orderId, customer.token(), 200).get("status").asText()).isEqualTo("DELIVERED");
    }
}
