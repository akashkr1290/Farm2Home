package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;

import java.time.Duration;
import java.time.LocalDate;
import java.time.LocalDateTime;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;

class DeliveryTimeTests extends IntegrationTestBase {
    /** Packing takes 10 min and 1 km takes 4 min; 0.01 degrees north is 1.11 km. */
    @Test
    void packingAndDistance() throws Exception {
        String pin = pincode();
        double lat = 25 + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40);
        long product = product("Timed", 6);
        batch(product, 100, LocalDate.now().plusDays(10));
        long shop = retailer(pin, lat, 88.5);
        stockShop(shop, product, 100);
        String shopToken = token(user("RETAILER", mobile(), shop), "RETAILER", shop);
        Customer near = customer(pin, lat + 0.002, 88.5), far = customer(pin, lat + 0.03, 88.5);
        assertThat(availability(near)).isEqualTo("11 min");
        assertThat(availability(far)).isEqualTo("24 min");

        long id = om.readTree(order(far, product, 10, "COD").getResponse().getContentAsString()).get("id").asLong();
        assertThat(minutesLeft(far, id)).isBetween(23L, 24L);
        // still not packed after half an hour: the way to the customer is always left
        db.sql("UPDATE orders SET confirmed_at = confirmed_at - INTERVAL 30 MINUTE WHERE id = ?").param(id).update();
        assertThat(minutesLeft(far, id)).isBetween(13L, 14L);

        json(org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post("/api/v1/retailer/orders/" + id + "/accept"), shopToken, null, 200);
        shopStatus(shopToken, id, "PREPARING", null, 200);
        shopStatus(shopToken, id, "OUT_FOR_DELIVERY", null, 200);
        db.sql("UPDATE orders SET out_for_delivery_at = out_for_delivery_at - INTERVAL 5 MINUTE WHERE id = ?").param(id).update();
        assertThat(minutesLeft(far, id)).isBetween(8L, 9L);
        assertThat(db.sql("SELECT title FROM notifications WHERE type = 'OUT_FOR_DELIVERY' AND ref_id = ?").param(id).query(String.class).single())
                .isEqualTo("Your order arrives in about 14 min");
    }

    @Test
    void ownerSetsWholeMinutes() throws Exception {
        json(put("/api/v1/admin/settings"), ownerToken, "{\"packing_minutes\":\"ten\"}", 400);
        json(put("/api/v1/admin/settings"), ownerToken, "{\"minutes_per_km\":\"61\"}", 400);
        json(put("/api/v1/admin/settings"), ownerToken, "{\"packing_minutes\":\"10\"}", 200);
    }

    private String availability(Customer c) throws Exception {
        return get("/api/v1/customer/availability?addressId=" + c.addressId(), c.token(), 200).get("expectedDelivery").asText();
    }

    private long minutesLeft(Customer c, long id) throws Exception {
        JsonNode o = get("/api/v1/customer/orders/" + id, c.token(), 200);
        return Duration.between(LocalDateTime.now(), LocalDateTime.parse(o.get("expectedAt").asText())).plusSeconds(1).toMinutes();
    }
}
