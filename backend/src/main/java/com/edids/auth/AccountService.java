package com.edids.auth;

import com.edids.common.ApiException;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.client.RestClientException;

import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Locale;

/** Customer registration and forgotten passwords, both confirmed with a one-time code. */
@Service
public class AccountService {
    private static final Logger log = LoggerFactory.getLogger(AccountService.class);
    private static final String REGISTER = "REGISTER", RESET = "RESET";

    private final JdbcClient db;
    private final PasswordEncoder encoder;
    private final AuthService auth;
    private final SmsSender sms;
    private final EmailSender email;
    private final boolean smsEnabled;
    private final SecureRandom random = new SecureRandom();

    public AccountService(JdbcClient db, PasswordEncoder encoder, AuthService auth, SmsSender sms, EmailSender email,
                          @Value("${edids.sms.provider:log}") String smsProvider) {
        this.db = db; this.encoder = encoder; this.auth = auth; this.sms = sms; this.email = email;
        this.smsEnabled = !"log".equalsIgnoreCase(smsProvider);
    }

    /** SMS is offered in the app only when a real provider is configured. */
    public boolean smsEnabled() { return smsEnabled; }

    record Otp(long id, Long userId, String fullName, String mobile, String email, String passwordHash,
               String language, String otpHash, int attempts) {}

    @Transactional
    public void register(AuthDtos.Register r) {
        boolean bySms = "SMS".equals(r.channel());
        if (bySms && !smsEnabled) throw ApiException.unprocessable("SMS_UNAVAILABLE", "SMS is not available. Use email.");
        String mail = normalize(r.email());
        if (!bySms && mail == null) throw ApiException.badRequest("Email is required");
        ensureFree(r.mobile(), bySms ? null : mail);
        String destination = bySms ? r.mobile() : mail;
        limit(destination, REGISTER);
        String otp = newCode();
        db.sql("""
                INSERT INTO account_otps (purpose, destination, full_name, mobile, email, password_hash, language, otp_hash, expires_at)
                VALUES ('REGISTER',?,?,?,?,?,?,?, NOW(3) + INTERVAL ? MINUTE)""")
                .params(destination, r.fullName().trim(), r.mobile(), mail, encoder.encode(r.password()), r.language(),
                        hash(destination, REGISTER, otp), AuthService.OTP_TTL_MIN).update();
        send(destination, r.fullName().trim(), otp, false);
    }

    @Transactional(noRollbackFor = ApiException.class)
    public AuthDtos.Tokens confirmRegistration(AuthDtos.RegisterVerify r) {
        String destination = normalize(r.destination());
        Otp o = check(destination, REGISTER, r.otp());
        boolean byEmail = destination.contains("@");
        // someone else may have registered since the code was sent
        ensureFree(o.mobile(), byEmail ? o.email() : null);
        db.sql("""
                INSERT INTO users (role, full_name, mobile, email, email_verified, password_hash, preferred_language)
                VALUES ('CUSTOMER',?,?,?,?,?,COALESCE(?, 'hi'))""")
                .params(o.fullName(), o.mobile(), o.email(), byEmail, o.passwordHash(), o.language()).update();
        return auth.issue(auth.find(o.mobile(), "CUSTOMER").orElseThrow(), true);
    }

    /** Never says whether the account exists. */
    @Transactional
    public void forgotPassword(AuthDtos.ForgotPassword r) {
        Account a = account(r.login(), r.role());
        if (a == null) {
            log.info("Password reset asked for an account that is unknown or has no way to receive a code");
            return;
        }
        limit(a.destination(), RESET);
        String otp = newCode();
        db.sql("""
                INSERT INTO account_otps (purpose, destination, user_id, otp_hash, expires_at)
                VALUES ('RESET',?,?,?, NOW(3) + INTERVAL ? MINUTE)""")
                .params(a.destination(), a.id(), hash(a.destination(), RESET, otp), AuthService.OTP_TTL_MIN).update();
        send(a.destination(), a.name(), otp, true);
    }

    @Transactional(noRollbackFor = ApiException.class)
    public void resetPassword(AuthDtos.ResetPassword r) {
        Account a = account(r.login(), r.role());
        if (a == null) throw expired();
        Otp o = check(a.destination(), RESET, r.otp());
        if (o.userId() == null || o.userId() != a.id()) throw expired();
        db.sql("UPDATE users SET password_hash = ?, failed_login_count = 0, locked_until = NULL WHERE id = ?")
                .params(encoder.encode(r.newPassword()), a.id()).update();
        // log out every phone that used the old password
        db.sql("UPDATE refresh_tokens SET revoked = TRUE WHERE user_id = ? AND revoked = FALSE").param(a.id()).update();
    }

    record Account(long id, String name, String destination) {}

    /** The active account with the address its code goes to, or null. */
    private Account account(String login, String role) {
        record Row(long id, String fullName, String mobile, String loginEmail, String status) {}
        Row u = db.sql("SELECT id, full_name, mobile, login_email, status FROM users WHERE role = ? AND "
                        + (login.contains("@") ? "login_email" : "mobile") + " = ?")
                .params(role, normalize(login)).query(Row.class).optional().orElse(null);
        if (u == null || !"ACTIVE".equals(u.status())) return null;
        String destination = u.loginEmail() != null ? u.loginEmail() : smsEnabled ? u.mobile() : null;
        return destination == null ? null : new Account(u.id(), u.fullName(), destination);
    }

    private void ensureFree(String mobile, String mail) {
        if (auth.find(mobile, "CUSTOMER").isPresent()) {
            throw ApiException.conflict("MOBILE_TAKEN", "This mobile number is already registered. Please sign in.");
        }
        if (mail != null && db.sql("SELECT COUNT(*) FROM users WHERE login_email = ? AND role = 'CUSTOMER'").param(mail)
                .query(Integer.class).single() > 0) {
            throw ApiException.conflict("EMAIL_TAKEN", "This email is already registered. Please sign in.");
        }
    }

    private void limit(String destination, String purpose) {
        record Sent(int lastHour, int justNow) {}
        Sent s = db.sql("""
                SELECT COUNT(*) AS last_hour, COALESCE(SUM(created_at > NOW(3) - INTERVAL ? SECOND), 0) AS just_now
                FROM account_otps WHERE destination = ? AND purpose = ? AND created_at > NOW(3) - INTERVAL 1 HOUR""")
                .params(AuthService.OTP_RESEND_SEC, destination, purpose).query(Sent.class).single();
        if (s.lastHour() >= AuthService.OTP_MAX_PER_HOUR) throw AuthService.rateLimited("Too many codes requested. Try again later.");
        if (s.justNow() > 0) {
            throw AuthService.rateLimited("Please wait " + AuthService.OTP_RESEND_SEC + " seconds before asking for a new code.");
        }
    }

    /** Checks and uses up the latest code sent to [destination]. */
    private Otp check(String destination, String purpose, String otp) {
        Otp o = db.sql("""
                SELECT id, user_id, full_name, mobile, email, password_hash, language, otp_hash, attempts FROM account_otps
                WHERE destination = ? AND purpose = ? AND consumed = FALSE AND expires_at > NOW(3)
                ORDER BY id DESC LIMIT 1 FOR UPDATE""").params(destination, purpose).query(Otp.class).optional()
                .orElseThrow(AccountService::expired);
        if (o.attempts() >= AuthService.OTP_MAX_ATTEMPTS) throw AuthService.rateLimited("Too many wrong attempts. Ask for a new code.");
        if (!MessageDigest.isEqual(o.otpHash().getBytes(), hash(destination, purpose, otp).getBytes())) {
            db.sql("UPDATE account_otps SET attempts = attempts + 1 WHERE id = ?").param(o.id()).update();
            throw ApiException.unprocessable("OTP_INVALID", "Incorrect code");
        }
        // older codes must not work after this one
        db.sql("UPDATE account_otps SET consumed = TRUE WHERE destination = ? AND purpose = ?").params(destination, purpose).update();
        return o;
    }

    private void send(String destination, String name, String otp, boolean reset) {
        try {
            if (destination.contains("@")) email.sendOtp(destination, name, otp, reset);
            else sms.sendOtp(destination, otp);
        } catch (RestClientException e) {
            log.error("Could not send a code: {}", e.getMessage());
            throw new ApiException(HttpStatus.BAD_GATEWAY, "CODE_NOT_SENT", "Could not send the code. Please try again.");
        }
    }

    private String newCode() { return String.format("%06d", random.nextInt(1_000_000)); }

    static String hash(String destination, String purpose, String otp) {
        return AuthService.sha256(destination + ":" + purpose + ":" + otp);
    }

    static String normalize(String s) { return s == null || s.isBlank() ? null : s.trim().toLowerCase(Locale.ROOT); }

    private static ApiException expired() {
        return ApiException.unprocessable("OTP_EXPIRED", "The code is wrong or has expired. Ask for a new one.");
    }
}
