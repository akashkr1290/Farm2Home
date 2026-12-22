package com.edids.auth;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.web.client.RestClient;
import org.springframework.web.util.HtmlUtils;

import java.time.Duration;
import java.util.List;
import java.util.Map;

/** Sends codes by email through Brevo; without an API key they are written to the log (testing only). */
@Configuration
public class EmailConfig {
    private static final Logger log = LoggerFactory.getLogger(EmailConfig.class);

    @Bean
    EmailSender emailSender(@Value("${edids.email.brevo.api-key:}") String apiKey,
                            @Value("${edids.email.brevo.base-url:https://api.brevo.com/v3}") String baseUrl,
                            @Value("${edids.email.from:}") String from,
                            @Value("${edids.email.from-name:Farm2Home}") String fromName) {
        if (apiKey.isBlank()) {
            log.warn("BREVO_API_KEY is not set: email codes are written to the log. Do not use in production.");
            return (email, name, otp, reset) -> log.info("[DEV-EMAIL] OTP for {} is {}", email, otp);
        }
        if (from.isBlank()) throw new IllegalStateException("EMAIL_FROM must be set when BREVO_API_KEY is set");
        var http = new SimpleClientHttpRequestFactory();
        http.setConnectTimeout(Duration.ofSeconds(5));
        http.setReadTimeout(Duration.ofSeconds(10));
        RestClient rc = RestClient.builder().requestFactory(http).baseUrl(baseUrl).defaultHeader("api-key", apiKey).build();
        return (email, name, otp, reset) -> rc.post().uri("/smtp/email").body(Map.of(
                "sender", Map.of("name", fromName, "email", from),
                "to", List.of(Map.of("email", email, "name", name)),
                "subject", otp + " is your " + fromName + " code",
                "htmlContent", html(fromName, name, otp, reset))).retrieve().toBodilessEntity();
    }

    private static String html(String app, String name, String otp, boolean reset) {
        return """
                <div style="font-family:Arial,sans-serif;max-width:440px;margin:auto;padding:24px;background:#ECEEF3;border-radius:16px;color:#26282E">
                <h2 style="margin:0 0 12px;color:#965F00">%s</h2>
                <p>Hello %s,</p><p>%s</p>
                <p style="font-size:32px;font-weight:bold;letter-spacing:8px;margin:16px 0">%s</p>
                <p style="color:#666C78">The code works for %d minutes. Do not share it with anyone. If you did not ask for it, ignore this email.</p>
                </div>""".formatted(HtmlUtils.htmlEscape(app), HtmlUtils.htmlEscape(name),
                reset ? "Use this code to set a new password:" : "Use this code to finish creating your account:",
                otp, AuthService.OTP_TTL_MIN);
    }
}
