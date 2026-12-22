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
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.locks.ReentrantLock;

/**
 * Finds a PIN code, village or town in India through Nominatim (OpenStreetMap).
 * The public server allows one request per second for the whole app and asks for caching,
 * so calls go through here and not from the phones. Only the search text is sent, nothing about the user.
 */
@Service
public class PlaceSearch {
    private static final Logger log = LoggerFactory.getLogger(PlaceSearch.class);
    private static final int CACHE_SIZE = 2000;
    private static final long GAP_NANOS = Duration.ofMillis(1100).toNanos();

    private final RestClient http;
    private final String nearby;
    private final ReentrantLock turn = new ReentrantLock(true);
    private long lastCall = System.nanoTime() - GAP_NANOS;
    private final Map<String, List<Place>> cache = new LinkedHashMap<>(64, 0.75f, true) {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, List<Place>> e) { return size() > CACHE_SIZE; }
    };

    public PlaceSearch(@Value("${edids.geo.search-url}") String url, @Value("${edids.geo.user-agent}") String userAgent,
                       @Value("${edids.geo.center-latitude}") double lat, @Value("${edids.geo.center-longitude}") double lng) {
        // villages share names across India: prefer the ones around our own area
        nearby = (lng - 1) + "," + (lat + 1) + "," + (lng + 1) + "," + (lat - 1);
        var f = new SimpleClientHttpRequestFactory();
        f.setConnectTimeout(Duration.ofSeconds(4));
        f.setReadTimeout(Duration.ofSeconds(6));
        http = RestClient.builder().requestFactory(f).baseUrl(url).defaultHeader("User-Agent", userAgent).build();
    }

    public record Place(String name, double latitude, double longitude) {}

    public List<Place> find(String text) {
        String q = text.strip().replaceAll("\\s+", " ").toLowerCase(Locale.ROOT);
        if (q.length() < 3 || q.length() > 100) throw ApiException.badRequest("Enter a PIN code, village or town");
        List<Place> known = cached(q);
        if (known != null) return known;
        turn.lock();
        try {
            known = cached(q); // another request may have fetched it while this one waited
            if (known != null) return known;
            long wait = GAP_NANOS - (System.nanoTime() - lastCall);
            if (wait > 0) Thread.sleep(Duration.ofNanos(wait));
            lastCall = System.nanoTime();
            List<Place> found = fetch(q);
            synchronized (cache) { cache.put(q, found); }
            return found;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw unavailable();
        } catch (RestClientException e) {
            log.warn("Place search failed: {}", e.getClass().getSimpleName());
            throw unavailable();
        } finally {
            turn.unlock();
        }
    }

    private List<Place> cached(String q) {
        synchronized (cache) { return cache.get(q); }
    }

    private List<Place> fetch(String q) {
        boolean pin = q.matches("[1-9][0-9]{5}");
        JsonNode r = http.get().uri(b -> b.path("/search")
                        .queryParam(pin ? "postalcode" : "q", "{q}")
                        .queryParam("countrycodes", "in").queryParam("format", "jsonv2").queryParam("limit", 5)
                        .queryParam("viewbox", nearby).build(q))
                .retrieve().body(JsonNode.class);
        List<Place> out = new ArrayList<>();
        if (r != null) for (JsonNode n : r) out.add(new Place(n.path("display_name").asText(), n.path("lat").asDouble(), n.path("lon").asDouble()));
        return List.copyOf(out);
    }

    private static ApiException unavailable() {
        return new ApiException(HttpStatus.SERVICE_UNAVAILABLE, "PLACE_SEARCH_UNAVAILABLE", "Place search is not available now. Move the map by hand.");
    }
}
