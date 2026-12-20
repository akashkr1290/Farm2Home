package com.edids.auth;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.client.RestClient;

import java.util.Map;

@Configuration
public class SmsConfig {
    private static final Logger log = LoggerFactory.getLogger(SmsConfig.class);

    @Bean
    SmsSender smsSender(@Value("${edids.sms.provider:log}") String provider,
                        @Value("${edids.sms.msg91.auth-key:}") String authKey,
                        @Value("${edids.sms.msg91.otp-template-id:}") String otpTemplate,
                        @Value("${edids.sms.msg91.alert-template-id:}") String alertTemplate) {
        if ("msg91".equalsIgnoreCase(provider)) {
            RestClient rc = RestClient.builder().baseUrl("https://control.msg91.com/api/v5")
                    .defaultHeader("authkey", authKey).build();
            return new SmsSender() {
                public void sendOtp(String mobile, String otp) {
                    flow(otpTemplate, mobile, Map.of("otp", otp));
                }
                public void send(String mobile, String text) {
                    flow(alertTemplate, mobile, Map.of("message", text));
                }
                private void flow(String template, String mobile, Map<String, String> vars) {
                    var recipient = new java.util.HashMap<String, String>(vars);
                    recipient.put("mobiles", "91" + mobile);
                    rc.post().uri("/flow").body(Map.of("template_id", template, "recipients", java.util.List.of(recipient)))
                            .retrieve().toBodilessEntity();
                }
            };
        }
        log.warn("SMS provider is 'log': OTPs are written to the log. Do not use in production.");
        return new SmsSender() {
            public void sendOtp(String mobile, String otp) { log.info("[DEV-SMS] OTP for {} is {}", mobile, otp); }
            public void send(String mobile, String text) { log.info("[DEV-SMS] to {}: {}", mobile, text); }
        };
    }
}
