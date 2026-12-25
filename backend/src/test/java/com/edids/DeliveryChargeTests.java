package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;

import java.time.LocalDate;
import java.time.LocalTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

class DeliveryChargeTests extends IntegrationTestBase {
    private static final String URL = "/api/v1/admin/delivery-charges";

    /** Other tests use the charges of a new installation. */
    @AfterEach
    void reset() throws Exception { save("20", "200", "", 200); }

    private JsonNode save(String normal, String free, String slots, int expect) throws Exception {
        return json(put(URL), ownerToken, "{\"normalCharge\":%s,\"freeAbove\":%s,\"slots\":[%s]}".formatted(normal, free, slots), expect);
    }

    private static String slot(LocalTime from, LocalTime to, int charge) {
        return "{\"startTime\":\"%s\",\"endTime\":\"%s\",\"charge\":%d}".formatted(from, to, charge);
    }

    @Test
    void chargeOfTheCurrentSlot() throws Exception {
        LocalTime now = LocalTime.now(ZoneId.of("Asia/Kolkata")).truncatedTo(ChronoUnit.MINUTES);
        String pin = pincode();
        double lat = 27 + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40);
        long product = product("Timed", 6); // 10 pieces are 60 rupees
        batch(product, 100, LocalDate.now().plusDays(10));
        long shop = retailer(pin, lat, 89.5);
        stockShop(shop, product, 100);
        Customer c = customer(pin, lat, 89.5);
        String availability = "/api/v1/customer/availability?addressId=" + c.addressId();

        save("20", "200", slot(now.minusHours(1), now.plusHours(1), 40) + "," + slot(now.plusHours(1), now.plusHours(3), 15), 200);
        JsonNode a = get(availability, c.token(), 200);
        assertThat(a.get("deliveryCharge").asInt()).isEqualTo(40);
        assertThat(a.get("chargeUntil").asText()).startsWith(now.plusHours(1).toString());
        assertThat(place(c, product, "20", 409).get("code").asText()).isEqualTo("DELIVERY_CHARGE_CHANGED");
        assertThat(place(c, product, "40", 201).get("grandTotal").asInt()).isEqualTo(100);
        assertThat(place(c, product, null, 201).get("deliveryCharge").asInt()).isEqualTo(40); // older apps

        save("20", "60", slot(now.minusHours(1), now.plusHours(1), 40), 200);
        assertThat(place(c, product, "0", 201).get("deliveryCharge").asInt()).isZero();
        save("20", "0", slot(now.plusHours(1), now.minusHours(1), 40), 200); // another slot, never free
        a = get(availability, c.token(), 200);
        assertThat(a.get("deliveryCharge").asInt()).isEqualTo(20);
        assertThat(a.has("chargeUntil")).isFalse();
        assertThat(place(c, product, "20", 201).get("deliveryCharge").asInt()).isEqualTo(20);
    }

    @Test
    void everyStartedKmAfterTheFirstCostsExtra() throws Exception {
        String pin = pincode();
        double lat = 27 + java.util.concurrent.ThreadLocalRandom.current().nextDouble(1, 40), km = 1 / 111.195;
        long product = product("Far", 6);
        batch(product, 200, LocalDate.now().plusDays(10));
        long shop = retailer(pin, lat, 88.5);
        stockShop(shop, product, 200);
        Customer near = customer(pin, lat + 0.9 * km, 88.5), far = customer(pin, lat + 2.4 * km, 88.5);
        json(put(URL), ownerToken, "{\"normalCharge\":20,\"perKm\":5,\"freeAbove\":200,\"slots\":[]}", 200);
        try {
            assertThat(place(near, product, "20", 201).get("deliveryCharge").asInt()).isEqualTo(20);
            assertThat(get("/api/v1/customer/availability?addressId=" + far.addressId(), far.token(), 200).get("deliveryCharge").asInt()).isEqualTo(30);
            assertThat(place(far, product, "20", 409).get("code").asText()).isEqualTo("DELIVERY_CHARGE_CHANGED");
            assertThat(place(far, product, "30", 201).get("grandTotal").asInt()).isEqualTo(90);
            assertThat(save("20", "60", "", 200).get("perKm").asInt()).isEqualTo(5); // an older owner app
            assertThat(place(far, product, "0", 201).get("deliveryCharge").asInt()).isZero();
        } finally {
            db.sql("UPDATE settings SET value = '0' WHERE setting_key = 'delivery_charge_per_km'").update();
        }
    }

    @Test
    void slotsCannotOverlap() throws Exception {
        LocalTime eight = LocalTime.of(20, 0), ten = LocalTime.of(22, 0), five = LocalTime.of(5, 0), four = LocalTime.of(4, 0), six = LocalTime.of(6, 0);
        save("20", "200", slot(eight, ten, 40) + "," + slot(ten, five, 60), 200);
        save("20", "200", slot(eight, ten, 40) + "," + slot(LocalTime.of(21, 0), LocalTime.of(23, 0), 60), 400);
        save("20", "200", slot(ten, five, 40) + "," + slot(four, six, 60), 400);
        save("20", "200", slot(eight, eight, 40), 400);
        save("-1", "200", "", 400);
        assertThat(get(URL, ownerToken, 200).get("slots")).hasSize(2);
        json(put(URL), token(user("FARM_STAFF", mobile(), null), "FARM_STAFF", null), "{\"normalCharge\":1,\"freeAbove\":1,\"slots\":[]}", 403);
    }

    private JsonNode place(Customer c, long product, String expected, int status) throws Exception {
        String body = "{\"addressId\":%d,\"paymentMethod\":\"COD\",\"items\":[{\"productId\":%d,\"unitCount\":10}]%s}"
                .formatted(c.addressId(), product, expected == null ? "" : ",\"expectedDeliveryCharge\":" + expected);
        var res = mvc.perform(post("/api/v1/customer/orders").header("Authorization", "Bearer " + c.token())
                .header("Idempotency-Key", UUID.randomUUID().toString()).contentType(MediaType.APPLICATION_JSON).content(body)).andReturn().getResponse();
        assertThat(res.getStatus()).as(res.getContentAsString()).isEqualTo(status);
        return om.readTree(res.getContentAsString());
    }
}
