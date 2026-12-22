package com.edids.auth;

import com.edids.common.ApiException;
import com.edids.security.AuthUser;
import com.edids.security.JwtService;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.LocalDateTime;
import java.util.HexFormat;
import java.util.Optional;

@Service
public class AuthService {
    static final int OTP_TTL_MIN = 5, OTP_MAX_ATTEMPTS = 3, OTP_MAX_PER_HOUR = 5, OTP_RESEND_SEC = 30;
    static final int MAX_FAILED_LOGINS = 5, LOCK_MINUTES = 15;

    private final JdbcClient db;
    private final PasswordEncoder encoder;
    private final JwtService jwt;
    private final SmsSender sms;
    private final SecureRandom random = new SecureRandom();

    public AuthService(JdbcClient db, PasswordEncoder encoder, JwtService jwt, SmsSender sms) {
        this.db = db; this.encoder = encoder; this.jwt = jwt; this.sms = sms;
    }

    record UserRow(long id, String role, String fullName, Long retailerId, String status, String passwordHash,
                   int failedLoginCount, LocalDateTime lockedUntil) {}

    Optional<UserRow> find(String mobile, String role) {
        return db.sql("""
                SELECT id, role, full_name, retailer_id, status, password_hash, failed_login_count, locked_until
                FROM users WHERE mobile = ? AND role = ?""").params(mobile, role).query(UserRow.class).optional();
    }

    /** Finds an account by mobile number or by its confirmed email. */
    private Optional<UserRow> findByLogin(String login, String role) {
        if (!login.contains("@")) return find(login.trim(), role);
        return db.sql("""
                SELECT id, role, full_name, retailer_id, status, password_hash, failed_login_count, locked_until
                FROM users WHERE login_email = ? AND role = ?""").params(AccountService.normalize(login), role).query(UserRow.class).optional();
    }

    @Transactional
    public void sendOtp(AuthDtos.OtpSend req) {
        if (!"CUSTOMER".equals(req.role())) {
            UserRow u = find(req.mobile(), req.role()).orElseThrow(() -> ApiException.notFound("Account"));
            ensureUsable(u);
        }
        int lastHour = db.sql("SELECT COUNT(*) FROM otp_requests WHERE mobile = ? AND created_at > NOW(3) - INTERVAL 1 HOUR")
                .param(req.mobile()).query(Integer.class).single();
        if (lastHour >= OTP_MAX_PER_HOUR) throw rateLimited("Too many OTP requests. Try again later.");
        Integer recent = db.sql("SELECT COUNT(*) FROM otp_requests WHERE mobile = ? AND created_at > NOW(3) - INTERVAL ? SECOND")
                .params(req.mobile(), OTP_RESEND_SEC).query(Integer.class).single();
        if (recent > 0) throw rateLimited("Please wait " + OTP_RESEND_SEC + " seconds before requesting a new OTP.");

        String otp = String.format("%06d", random.nextInt(1_000_000));
        db.sql("INSERT INTO otp_requests (mobile, otp_hash, expires_at) VALUES (?, ?, NOW(3) + INTERVAL ? MINUTE)")
                .params(req.mobile(), sha256(req.mobile() + ":" + otp), OTP_TTL_MIN).update();
        sms.sendOtp(req.mobile(), otp);
    }

    @Transactional(noRollbackFor = ApiException.class)
    public AuthDtos.Tokens verifyOtp(AuthDtos.OtpVerify req) {
        record Otp(long id, String otpHash, int attempts) {}
        Otp o = db.sql("""
                SELECT id, otp_hash, attempts FROM otp_requests
                WHERE mobile = ? AND consumed = FALSE AND expires_at > NOW(3)
                ORDER BY id DESC LIMIT 1 FOR UPDATE""").param(req.mobile()).query(Otp.class).optional()
                .orElseThrow(() -> ApiException.unprocessable("OTP_EXPIRED", "OTP expired. Please request a new one."));
        if (o.attempts() >= OTP_MAX_ATTEMPTS) throw rateLimited("Too many wrong attempts. Request a new OTP.");
        if (!MessageDigest.isEqual(o.otpHash().getBytes(), sha256(req.mobile() + ":" + req.otp()).getBytes())) {
            db.sql("UPDATE otp_requests SET attempts = attempts + 1 WHERE id = ?").param(o.id()).update();
            throw ApiException.unprocessable("OTP_INVALID", "Incorrect OTP");
        }
        db.sql("UPDATE otp_requests SET consumed = TRUE WHERE id = ?").param(o.id()).update();

        boolean isNew = false;
        UserRow u = find(req.mobile(), req.role()).orElse(null);
        if (u == null) {
            if (!"CUSTOMER".equals(req.role())) throw ApiException.notFound("Account");
            String name = req.fullName() == null || req.fullName().isBlank() ? "Customer" : req.fullName().trim();
            db.sql("INSERT INTO users (role, full_name, mobile) VALUES ('CUSTOMER', ?, ?)").params(name, req.mobile()).update();
            u = find(req.mobile(), req.role()).orElseThrow();
            isNew = true;
        }
        ensureUsable(u);
        return issue(u, isNew);
    }

    @Transactional(noRollbackFor = ApiException.class)
    public AuthDtos.Tokens passwordLogin(AuthDtos.PasswordLogin req) {
        UserRow u = findByLogin(req.login(), req.role()).orElse(null);
        if (u == null || u.passwordHash() == null) {
            throw new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS", "Mobile / email or password is wrong");
        }
        if (u.lockedUntil() != null && u.lockedUntil().isAfter(LocalDateTime.now())) {
            throw new ApiException(HttpStatus.LOCKED, "ACCOUNT_LOCKED", "Account locked for " + LOCK_MINUTES + " minutes after failed attempts");
        }
        ensureUsable(u);
        if (!encoder.matches(req.password(), u.passwordHash())) {
            int n = u.failedLoginCount() + 1;
            db.sql("UPDATE users SET failed_login_count = ?, locked_until = IF(? >= ?, NOW(3) + INTERVAL ? MINUTE, NULL) WHERE id = ?")
                    .params(n >= MAX_FAILED_LOGINS ? 0 : n, n, MAX_FAILED_LOGINS, LOCK_MINUTES, u.id()).update();
            throw new ApiException(HttpStatus.UNAUTHORIZED, "INVALID_CREDENTIALS", "Mobile / email or password is wrong");
        }
        db.sql("UPDATE users SET failed_login_count = 0, locked_until = NULL WHERE id = ?").param(u.id()).update();
        return issue(u, false);
    }

    @Transactional
    public AuthDtos.Tokens refresh(String token) {
        record Rt(long id, long userId) {}
        Rt rt = db.sql("SELECT id, user_id FROM refresh_tokens WHERE token_hash = ? AND revoked = FALSE AND expires_at > NOW(3) FOR UPDATE")
                .param(sha256(token)).query(Rt.class).optional()
                .orElseThrow(() -> new ApiException(HttpStatus.UNAUTHORIZED, "TOKEN_EXPIRED", "Please log in again"));
        db.sql("UPDATE refresh_tokens SET revoked = TRUE WHERE id = ?").param(rt.id()).update(); // rotation
        UserRow u = db.sql("""
                SELECT id, role, full_name, retailer_id, status, password_hash, failed_login_count, locked_until
                FROM users WHERE id = ?""").param(rt.userId()).query(UserRow.class).single();
        ensureUsable(u);
        return issue(u, false);
    }

    public void logout(String token) {
        db.sql("UPDATE refresh_tokens SET revoked = TRUE WHERE token_hash = ?").param(sha256(token)).update();
    }

    private void ensureUsable(UserRow u) {
        if (!"ACTIVE".equals(u.status())) throw ApiException.forbidden();
        if (u.retailerId() != null) {
            String rs = db.sql("SELECT status FROM retailers WHERE id = ?").param(u.retailerId()).query(String.class).single();
            if (!"ACTIVE".equals(rs)) throw new ApiException(HttpStatus.FORBIDDEN, "RETAILER_INACTIVE", "This shop is inactive");
        }
    }

    AuthDtos.Tokens issue(UserRow u, boolean isNew) {
        AuthUser au = new AuthUser(u.id(), u.role(), u.retailerId());
        byte[] raw = new byte[32];
        random.nextBytes(raw);
        String refresh = HexFormat.of().formatHex(raw);
        db.sql("INSERT INTO refresh_tokens (user_id, token_hash, expires_at) VALUES (?, ?, NOW(3) + INTERVAL ? DAY)")
                .params(u.id(), sha256(refresh), jwt.refreshDays(u.role())).update();
        db.sql("UPDATE users SET last_login_at = NOW(3) WHERE id = ?").param(u.id()).update();
        return new AuthDtos.Tokens(jwt.issueAccess(au), jwt.accessTtlSeconds(), refresh, u.id(), u.role(),
                u.retailerId(), u.fullName(), isNew);
    }

    static ApiException rateLimited(String msg) {
        return new ApiException(HttpStatus.TOO_MANY_REQUESTS, "RATE_LIMITED", msg);
    }

    static String sha256(String s) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(s.getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }
}
