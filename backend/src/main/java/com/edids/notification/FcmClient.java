package com.edids.notification;

import com.google.auth.oauth2.GoogleCredentials;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatusCode;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientResponseException;

import java.io.FileInputStream;
import java.util.List;
import java.util.Map;

/** Minimal FCM HTTP v1 client (no Firebase Admin SDK, keeps the image small). */
@Component
public class FcmClient {
    private static final Logger log = LoggerFactory.getLogger(FcmClient.class);
    private final GoogleCredentials creds;
    private final String projectId;
    private final RestClient http = RestClient.create();

    public enum Result { SENT, INVALID_TOKEN, FAILED, DISABLED }

    public FcmClient(@Value("${edids.fcm.credentials-file:}") String file, @Value("${edids.fcm.project-id:}") String projectId) {
        GoogleCredentials c = null;
        if (!file.isBlank() && !projectId.isBlank()) {
            try (var in = new FileInputStream(file)) {
                c = GoogleCredentials.fromStream(in).createScoped(List.of("https://www.googleapis.com/auth/firebase.messaging"));
            } catch (Exception e) {
                log.error("FCM credentials could not be loaded from {}; push disabled", file, e);
            }
        } else {
            log.warn("FCM not configured; push notifications disabled (in-app list still works)");
        }
        this.creds = c;
        this.projectId = projectId;
    }

    public Result send(String token, String title, String body, Map<String, String> data, boolean urgent) {
        if (creds == null) return Result.DISABLED;
        try {
            creds.refreshIfExpired();
            Map<String, Object> android = urgent
                    ? Map.of("priority", "HIGH", "notification", Map.of("channel_id", "new_orders", "sound", "order_alarm"))
                    : Map.of("priority", "NORMAL");
            Map<String, Object> msg = Map.of("message", Map.of(
                    "token", token,
                    "notification", Map.of("title", title, "body", body),
                    "data", data,
                    "android", android));
            http.post().uri("https://fcm.googleapis.com/v1/projects/{p}/messages:send", projectId)
                    .header("Authorization", "Bearer " + creds.getAccessToken().getTokenValue())
                    .body(msg).retrieve().toBodilessEntity();
            return Result.SENT;
        } catch (RestClientResponseException e) {
            HttpStatusCode s = e.getStatusCode();
            if (s.value() == 404 || (s.value() == 400 && e.getResponseBodyAsString().contains("UNREGISTERED"))) return Result.INVALID_TOKEN;
            log.warn("FCM send failed: {} {}", s, e.getResponseBodyAsString());
            return Result.FAILED;
        } catch (Exception e) {
            log.warn("FCM send failed: {}", e.getMessage());
            return Result.FAILED;
        }
    }
}
