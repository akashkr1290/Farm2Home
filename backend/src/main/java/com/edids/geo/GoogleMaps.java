package com.edids.geo;

import com.edids.common.ApiException;
import com.fasterxml.jackson.databind.JsonNode;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;

import java.time.Duration;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Google place search and addresses. Calls go through here so the server key never reaches a phone.
 * Only the search text or the point is sent, nothing about the user. Results are not stored (Google's terms).
 */
@Service
public class GoogleMaps {
    private static final Logger log = LoggerFactory.getLogger(GoogleMaps.class);
    private static final double NEARBY_METRES = 50_000; // the largest circle Google accepts

    private final RestClient places, geocoder;
    private final String serverKey, webKey;
    private final double latitude, longitude;

    public GoogleMaps(@Value("${edids.google-maps.server-key:}") String serverKey, @Value("${edids.google-maps.web-key:}") String webKey,
                      @Value("${edids.google-maps.places-url}") String placesUrl, @Value("${edids.google-maps.geocode-url}") String geocodeUrl,
                      @Value("${edids.geo.center-latitude}") double latitude, @Value("${edids.geo.center-longitude}") double longitude) {
        this.serverKey = serverKey.trim(); this.webKey = webKey.trim(); this.latitude = latitude; this.longitude = longitude;
        var f = new SimpleClientHttpRequestFactory();
        f.setConnectTimeout(Duration.ofSeconds(4));
        f.setReadTimeout(Duration.ofSeconds(6));
        places = RestClient.builder().requestFactory(f).baseUrl(placesUrl).build();
        geocoder = RestClient.builder().requestFactory(f).baseUrl(geocodeUrl).build();
    }

    /** Google is used only when both keys are set: its search results may not be shown on another map. */
    public boolean enabled() { return !serverKey.isEmpty() && !webKey.isEmpty(); }

    /** Public by nature (it is in the web page); limited to our website in the Google console. */
    public String webKey() { return enabled() ? webKey : null; }

    public record Suggestion(String id, String name, String area) {}

    public record Spot(String name, String area, String pincode, double latitude, double longitude) {}

    /** Places while the user types. [session] groups the letters of one search into one billing session. */
    public List<Suggestion> suggest(String text, String session, String language) {
        Map<String, Object> body = new HashMap<>(Map.of(
                "input", text, "includedRegionCodes", List.of("in"), "languageCode", language,
                "locationBias", Map.of("circle", Map.of("radius", NEARBY_METRES,
                        "center", Map.of("latitude", latitude, "longitude", longitude)))));
        if (session != null) body.put("sessionToken", session);
        JsonNode r = call(() -> places.post().uri("/v1/places:autocomplete").header("X-Goog-Api-Key", serverKey)
                .header("X-Goog-FieldMask", "suggestions.placePrediction.placeId,suggestions.placePrediction.structuredFormat")
                .body(body).retrieve().body(JsonNode.class));
        List<Suggestion> out = new ArrayList<>();
        for (JsonNode s : r.path("suggestions")) {
            JsonNode p = s.path("placePrediction"), f = p.path("structuredFormat");
            if (!p.path("placeId").asText().isEmpty()) {
                out.add(new Suggestion(p.path("placeId").asText(), f.path("mainText").path("text").asText(), f.path("secondaryText").path("text").asText()));
            }
        }
        return out;
    }

    public Spot place(String id, String session, String language) {
        JsonNode r = call(() -> places.get().uri(b -> {
                    b.path("/v1/places/{id}").queryParam("languageCode", "{l}");
                    return session == null ? b.build(id, language) : b.queryParam("sessionToken", "{s}").build(id, language, session);
                }).header("X-Goog-Api-Key", serverKey).header("X-Goog-FieldMask", "location,formattedAddress,addressComponents")
                .retrieve().body(JsonNode.class));
        JsonNode at = r.path("location");
        if (!at.has("latitude")) throw ApiException.notFound("Place");
        return spot(r.path("addressComponents"), "longText", r.path("formattedAddress").asText(),
                at.path("latitude").asDouble(), at.path("longitude").asDouble());
    }

    /** Address of a point chosen with GPS or by moving the map. */
    public Spot at(double lat, double lng, String language) {
        JsonNode r = call(() -> geocoder.get().uri(b -> b.path("/maps/api/geocode/json").queryParam("latlng", "{p}")
                        .queryParam("language", "{l}").queryParam("key", "{k}").build(lat + "," + lng, language, serverKey))
                .retrieve().body(JsonNode.class));
        String status = r.path("status").asText();
        if (!status.equals("OK") && !status.equals("ZERO_RESULTS")) {
            log.warn("Google address lookup refused: {}", status);
            throw unavailable();
        }
        JsonNode best = r.path("results").path(0);
        return spot(best.path("address_components"), "long_name", best.path("formatted_address").asText(), lat, lng);
    }

    private static Spot spot(JsonNode components, String textField, String address, double lat, double lng) {
        Map<String, String> byType = new HashMap<>();
        for (JsonNode c : components) for (JsonNode t : c.path("types")) byType.putIfAbsent(t.asText(), c.path(textField).asText());
        String name = null;
        for (String t : List.of("sublocality", "locality", "administrative_area_level_4", "administrative_area_level_3")) {
            if (name == null) name = byType.get(t);
        }
        String pin = byType.getOrDefault("postal_code", "").replace(" ", "");
        return new Spot(name == null ? "" : name, address, pin.matches("[0-9]{6}") ? pin : "", lat, lng);
    }

    private interface Call { JsonNode run(); }

    private static JsonNode call(Call c) {
        try {
            JsonNode r = c.run();
            if (r != null) return r;
        } catch (RestClientException e) {
            // the message can hold the request address with the key, so only the kind of error is logged
            log.warn("Google Maps call failed: {}", e.getClass().getSimpleName());
        }
        throw unavailable();
    }

    private static ApiException unavailable() {
        return new ApiException(HttpStatus.SERVICE_UNAVAILABLE, "PLACE_SEARCH_UNAVAILABLE", "Place search is not available now. Move the map by hand.");
    }
}
