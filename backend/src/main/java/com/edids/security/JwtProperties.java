package com.edids.security;

import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties(prefix = "edids.jwt")
public record JwtProperties(String secret, long accessTtlMinutes, long customerRefreshDays, long staffRefreshDays) {}
