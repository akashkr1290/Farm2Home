package com.edids.security;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.springframework.stereotype.Service;

import javax.crypto.SecretKey;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Date;

@Service
public class JwtService {
    private final SecretKey key;
    private final JwtProperties props;

    public JwtService(JwtProperties props) {
        if (props.secret() == null || props.secret().length() < 32) {
            throw new IllegalStateException("edids.jwt.secret must be at least 32 characters");
        }
        this.props = props;
        this.key = Keys.hmacShaKeyFor(props.secret().getBytes(StandardCharsets.UTF_8));
    }

    public String issueAccess(AuthUser u) {
        Instant now = Instant.now();
        var b = Jwts.builder().subject(String.valueOf(u.id())).claim("role", u.role())
                .issuedAt(Date.from(now)).expiration(Date.from(now.plus(props.accessTtlMinutes(), ChronoUnit.MINUTES)));
        if (u.retailerId() != null) b.claim("rid", u.retailerId());
        return b.signWith(key).compact();
    }

    public long accessTtlSeconds() { return props.accessTtlMinutes() * 60; }

    public AuthUser parse(String token) {
        Claims c = Jwts.parser().verifyWith(key).build().parseSignedClaims(token).getPayload();
        Object rid = c.get("rid");
        return new AuthUser(Long.parseLong(c.getSubject()), c.get("role", String.class),
                rid == null ? null : ((Number) rid).longValue());
    }

    public long refreshDays(String role) {
        return "CUSTOMER".equals(role) ? props.customerRefreshDays() : props.staffRefreshDays();
    }
}
