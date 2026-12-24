package com.edids;

import com.fasterxml.jackson.databind.JsonNode;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.request.MockMvcRequestBuilders;

import static org.assertj.core.api.Assertions.assertThat;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;

class PictureTests extends IntegrationTestBase {
    @Test
    void onlyTheAdminChangesPictures() throws Exception {
        String admin = token(user("ADMIN", mobile(), null), "ADMIN", null);
        String url = "/api/v1/admin/products/" + product("Pictured", 6);
        assertThat(send(url, ownerToken, JPEG, 403).has("imageUrl")).isFalse();
        assertThat(send(url, admin, "not a photo".getBytes(), 400).get("message").asText()).contains("not a photo");

        String first = send(url, admin, JPEG, 200).get("imageUrl").asText();
        assertThat(mvc.perform(MockMvcRequestBuilders.get("/api/v1" + first)).andReturn().getResponse().getContentAsByteArray()).isEqualTo(JPEG); // no login
        // an owner who saves the variety cannot change or lose the picture
        JsonNode p = json(put(url), ownerToken, "{\"name\":\"Pictured %s\",\"saleUnit\":\"PIECE\",\"price\":7,\"imageUrl\":\"/x\"}".formatted(mobile()), 200);
        assertThat(p.get("imageUrl").asText()).isEqualTo(first);

        String second = send(url, admin, JPEG, 200).get("imageUrl").asText();
        assertThat(second).isNotEqualTo(first);
        get("/api/v1" + first, null, 404);
        get("/api/v1/public/pictures/..%2Fsecret.jpg", null, 400);
        json(delete(url + "/picture"), ownerToken, null, 403);
        assertThat(json(delete(url + "/picture"), admin, null, 200).has("imageUrl")).isFalse();
        get("/api/v1" + second, null, 404);
    }

    private JsonNode send(String url, String token, byte[] picture, int expect) throws Exception {
        return json(post(url + "/picture").contentType(MediaType.IMAGE_JPEG).content(picture), token, null, expect);
    }
}
