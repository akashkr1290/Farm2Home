package com.edids.validity;

import com.edids.common.ApiException;
import com.edids.common.Audit;
import com.edids.notification.NotificationService;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The admin decides until when the owner and the shops can use the app. After the last day they are locked and customers
 * cannot order; orders already placed can still be delivered and nothing is deleted. The admin is never locked.
 */
@Service
public class AppValidity {
    private static final Set<Long> WARN_DAYS = Set.of(15L, 7L, 3L, 1L);

    private final JdbcClient db;
    private final Audit audit;
    private final PasswordEncoder encoder;
    private final NotificationService notify;
    private final ZoneId zone;

    public AppValidity(JdbcClient db, Audit audit, PasswordEncoder encoder, NotificationService notify,
                       @Value("${edids.business-zone:Asia/Kolkata}") String zone) {
        this.db = db; this.audit = audit; this.encoder = encoder; this.notify = notify; this.zone = ZoneId.of(zone);
    }

    /** {@code daysLeft} is 0 on the last day. No date means no limit. */
    public record Status(LocalDate validUntil, Long daysLeft, boolean ended, String adminMobile) {}

    public record Change(String action, LocalDate validUntil, String byName, LocalDateTime createdAt) {}

    public Status status() {
        LocalDate until = until();
        Long left = until == null ? null : ChronoUnit.DAYS.between(LocalDate.now(zone), until);
        String admin = db.sql("SELECT mobile FROM users WHERE role = 'ADMIN' AND status = 'ACTIVE' ORDER BY id LIMIT 1").query(String.class)
                .optional().orElse(null);
        return new Status(until, left, left != null && left < 0, admin);
    }

    public boolean ended() {
        LocalDate until = until();
        return until != null && until.isBefore(LocalDate.now(zone));
    }

    private LocalDate until() {
        record Row(LocalDate validUntil) {}
        return db.sql("SELECT valid_until FROM app_validity ORDER BY id DESC LIMIT 1").query(Row.class).optional().map(Row::validUntil).orElse(null);
    }

    public List<Change> history() {
        return db.sql("""
                SELECT v.action, v.valid_until, u.full_name AS by_name, v.created_at
                FROM app_validity v JOIN users u ON u.id = v.created_by ORDER BY v.id DESC LIMIT 50""").query(Change.class).list();
    }

    /** New last day, or no limit with null. */
    @Transactional
    public Status set(LocalDate until, long adminId) {
        if (until != null && until.isBefore(LocalDate.now(zone))) throw ApiException.badRequest("The date is already over");
        save(until == null ? "NO_LIMIT" : "SET", until, adminId);
        return status();
    }

    @Transactional
    public Status stop(String password, long adminId) {
        String hash = db.sql("SELECT password_hash FROM users WHERE id = ?").param(adminId).query(String.class).optional().orElse(null);
        if (hash == null || !encoder.matches(password, hash))
            throw new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, "WRONG_PASSWORD", "The password is wrong");
        save("STOP", LocalDate.now(zone).minusDays(1), adminId);
        return status();
    }

    private void save(String action, LocalDate until, long adminId) {
        Map<String, Object> old = new HashMap<>(), now = new HashMap<>();
        old.put("validUntil", until());
        now.put("validUntil", until);
        db.sql("INSERT INTO app_validity (action, valid_until, created_by) VALUES (?,?,?)").params(action, until, adminId).update();
        audit.log(adminId, "APP_" + action, "app_validity", null, old, now);
    }

    @Scheduled(cron = "0 0 9 * * *", zone = "${edids.business-zone:Asia/Kolkata}")
    public void warn() {
        Status s = status();
        if (s.daysLeft() == null || !WARN_DAYS.contains(s.daysLeft())) return;
        notify.toOwners("PAYMENT_APP_PLAN", "App plan ends in " + s.daysLeft() + (s.daysLeft() == 1 ? " day" : " days"),
                "Last day: " + s.validUntil() + ". Call the admin to renew it.", null, null);
    }
}
