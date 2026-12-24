package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

/** Items sold by weight or volume: sizes, stock in grams, orders and texts. */
class OtherItemTests extends IntegrationTestBase {
    @Test
    void itemByWeightIsStockedInGramsAndSoldInItsSizes() throws Exception {
        String name = "Feed " + UUID.randomUUID().toString().substring(0, 8);
        json(post("/api/v1/admin/products"), ownerToken,
                "{\"name\":\"" + name + "\",\"sizes\":[{\"saleUnit\":\"KG_1\",\"price\":40},{\"saleUnit\":\"L_1\",\"price\":50}]}", 400);
        JsonNode p = json(post("/api/v1/admin/products"), ownerToken,
                "{\"name\":\"" + name + "\",\"sizes\":[{\"saleUnit\":\"KG_1\",\"price\":40},{\"saleUnit\":\"G_250\",\"price\":12}]}", 201);
        long id = p.get("id").asLong();
        assertThat(p.get("baseUnit").asText()).isEqualTo("GRAM");
        assertThat(p.get("lowStockThreshold").asInt()).isEqualTo(5000);
        json(put("/api/v1/admin/products/" + id), ownerToken,
                "{\"name\":\"" + name + "\",\"sizes\":[{\"saleUnit\":\"L_1\",\"price\":50}]}", 400);

        String pin = pincode();
        batch(id, 20_000, LocalDate.now().plusDays(90));
        long shop = retailer(pin, 15.5, 72.5);
        long shopUser = user("RETAILER", mobile(), shop);
        stockShop(shop, id, 1_500);
        assertThat(db.sql("SELECT body FROM notifications WHERE user_id = ? AND type = 'DISPATCH_CREATED'").param(shopUser).query(String.class).single())
                .contains(name + " 1.5 kg");
        Customer c = customer(pin, 15.5, 72.5);
        String body = """
                {"addressId":%d,"paymentMethod":"COD","items":[{"productId":%d,"saleUnit":"%s","unitCount":%d}]}""";
        JsonNode o = json(post("/api/v1/customer/orders").header("Idempotency-Key", UUID.randomUUID().toString()), c.token(),
                body.formatted(c.addressId(), id, "G_250", 5), 201);
        assertThat(o.get("itemsTotal").asInt()).isEqualTo(60);
        assertThat(available(shop, id)).isEqualTo(250);
        json(post("/api/v1/customer/orders").header("Idempotency-Key", UUID.randomUUID().toString()), c.token(),
                body.formatted(c.addressId(), id, "KG_1", 2), 409);
    }
}
