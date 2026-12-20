package com.edids.payment;

import com.edids.common.ApiException;
import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.HexFormat;
import java.util.Map;

/** Thin Razorpay REST client (orders, refunds, payment lookup) and signature checks. */
@Component
public class RazorpayClient {
    private final String keyId, keySecret, webhookSecret;
    private final RestClient http;

    public RazorpayClient(@Value("${edids.razorpay.key-id:}") String keyId,
                          @Value("${edids.razorpay.key-secret:}") String keySecret,
                          @Value("${edids.razorpay.webhook-secret:}") String webhookSecret,
                          @Value("${edids.razorpay.base-url:https://api.razorpay.com/v1}") String baseUrl) {
        this.keyId = keyId; this.keySecret = keySecret; this.webhookSecret = webhookSecret;
        String basic = Base64.getEncoder().encodeToString((keyId + ":" + keySecret).getBytes(StandardCharsets.UTF_8));
        this.http = RestClient.builder().baseUrl(baseUrl).defaultHeader("Authorization", "Basic " + basic).build();
    }

    public boolean enabled() { return !keyId.isBlank() && !keySecret.isBlank(); }
    public String keyId() { return keyId; }

    private void require() {
        if (!enabled()) throw new ApiException(HttpStatus.SERVICE_UNAVAILABLE, "PAYMENT_GATEWAY_ERROR",
                "Online payment is not available right now. Your order is still confirmed; you can pay cash on delivery.");
    }

    public String createOrder(long amountPaise, String receipt) {
        require();
        JsonNode n = http.post().uri("/orders").body(Map.of("amount", amountPaise, "currency", "INR", "receipt", receipt))
                .retrieve().body(JsonNode.class);
        return n.get("id").asText();
    }

    public String refund(String paymentId, long amountPaise, String receipt) {
        require();
        JsonNode n = http.post().uri("/payments/{id}/refund", paymentId)
                .body(Map.of("amount", amountPaise, "receipt", receipt)).retrieve().body(JsonNode.class);
        return n.get("id").asText();
    }

    /** Payments made against a gateway order (used by the reconciliation job). */
    public JsonNode orderPayments(String gatewayOrderId) {
        require();
        return http.get().uri("/orders/{id}/payments", gatewayOrderId).retrieve().body(JsonNode.class);
    }

    public boolean checkoutSignatureValid(String orderId, String paymentId, String signature) {
        return enabled() && constantEq(hmac(keySecret, orderId + "|" + paymentId), signature);
    }

    public boolean webhookSignatureValid(String body, String signature) {
        return !webhookSecret.isBlank() && signature != null && constantEq(hmac(webhookSecret, body), signature);
    }

    static String hmac(String secret, String data) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
            return HexFormat.of().formatHex(mac.doFinal(data.getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static boolean constantEq(String a, String b) {
        return b != null && MessageDigest.isEqual(a.getBytes(StandardCharsets.UTF_8), b.getBytes(StandardCharsets.UTF_8));
    }
}
