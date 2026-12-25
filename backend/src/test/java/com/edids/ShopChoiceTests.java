package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;

import java.time.LocalDate;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;

/** The customer may take another shop than the nearest one. */
class ShopChoiceTests extends IntegrationTestBase {
    private static final double KM = 1 / 111.195;

    @Test
    void orderGoesToTheChosenShopWithItsOwnStockAndCharge() throws Exception {
        String pin = pincode();
        double lat = 27 + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40), lng = 87.5;
        long product = product("Choice", 6);
        batch(product, 200, LocalDate.now().plusDays(10));
        long near = retailer(pin, lat, lng), second = retailer(pin, lat + 2.5 * KM, lng), outside = retailer(pin, lat + 9 * KM, lng);
        stockShop(near, product, 100);
        stockShop(second, product, 20);
        Customer c = customer(pin, lat, lng), stranger = customer(pin, lat, lng);
        db.sql("UPDATE settings SET value = '5' WHERE setting_key = 'delivery_charge_per_km'").update();
        try {
            JsonNode shops = get("/api/v1/customer/shops?addressId=" + c.addressId(), c.token(), 200);
            assertThat(shops.findValuesAsText("retailerId")).containsExactly("" + near, "" + second);
            assertThat(shops.get(1).get("deliveryCharge").asInt()).isEqualTo(30);
            assertThat(shops.get(1).get("open").asBoolean()).isTrue();
            assertThat(shops.get(1).get("mobile").asText()).hasSize(10);
            get("/api/v1/customer/shops?addressId=" + c.addressId(), stranger.token(), 404);

            String availability = "/api/v1/customer/availability?addressId=" + c.addressId();
            assertThat(get(availability, c.token(), 200).get("retailerId").asLong()).isEqualTo(near);
            JsonNode a = get(availability + "&retailerId=" + second, c.token(), 200);
            assertThat(a.get("retailerId").asLong()).isEqualTo(second);
            assertThat(a.get("deliveryCharge").asInt()).isEqualTo(30);
            assertThat(get(availability + "&retailerId=" + outside, c.token(), 200).get("retailerId").asLong()).isEqualTo(near);

            JsonNode o = place(c, product, 10, second, 201);
            assertThat(o.get("retailerId").asLong()).isEqualTo(second);
            assertThat(o.get("grandTotal").asInt()).isEqualTo(90);
            // the nearest shop has enough, but it was not chosen
            assertThat(place(c, product, 11, second, 409).get("code").asText()).isEqualTo("INSUFFICIENT_STOCK");
            assertThat(place(c, product, 10, outside, 422).get("code").asText()).isEqualTo("SHOP_CLOSED");
            assertThat(place(c, product, 11, null, 201).get("retailerId").asLong()).isEqualTo(near);
            assertThat(available(near, product)).isEqualTo(89);
            assertThat(available(second, product)).isEqualTo(10);

            db.sql("UPDATE retailers SET opening_time = '00:00:00', closing_time = '00:00:01' WHERE id = ?").param(second).update();
            assertThat(get("/api/v1/customer/shops?addressId=" + c.addressId(), c.token(), 200).get(1).get("open").asBoolean()).isFalse();
            assertThat(get(availability + "&retailerId=" + second, c.token(), 200).get("retailerId").asLong()).isEqualTo(near);
        } finally {
            db.sql("UPDATE settings SET value = '0' WHERE setting_key = 'delivery_charge_per_km'").update();
        }
    }

    private JsonNode place(Customer c, long product, int units, Long shop, int status) throws Exception {
        String body = "{\"addressId\":%d,\"paymentMethod\":\"COD\",\"items\":[{\"productId\":%d,\"unitCount\":%d}]%s}"
                .formatted(c.addressId(), product, units, shop == null ? "" : ",\"retailerId\":" + shop);
        var res = mvc.perform(post("/api/v1/customer/orders").header("Authorization", "Bearer " + c.token())
                .header("Idempotency-Key", UUID.randomUUID().toString()).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse();
        assertThat(res.getStatus()).as(res.getContentAsString()).isEqualTo(status);
        return om.readTree(res.getContentAsString());
    }
}
