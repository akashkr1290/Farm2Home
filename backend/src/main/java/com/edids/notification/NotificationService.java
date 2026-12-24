package com.edids.notification;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

import java.time.LocalDateTime;
import java.util.Comparator;
import java.util.List;
import java.util.Map;

/**
 * Stores notifications and pushes them after the business transaction commits, so a push failure never
 * rolls back an order or stock change (SRS 8.2).
 */
@Service
public class NotificationService {
    public static final java.util.Set<String> URGENT = java.util.Set.of("NEW_ORDER", "ORDER_NOT_ACCEPTED");
    private final JdbcClient db;
    private final PushDispatcher push;

    public NotificationService(JdbcClient db, PushDispatcher push) { this.db = db; this.push = push; }

    public void toUser(long userId, String type, String title, String body, String refType, Long refId) {
        var kh = new GeneratedKeyHolder();
        db.sql("INSERT INTO notifications (user_id, type, title, body, ref_type, ref_id) VALUES (?,?,?,?,?,?)")
                .params(userId, type, trim(title, 120), trim(body, 500), refType, refId).update(kh);
        long id = kh.getKey().longValue();
        if (TransactionSynchronizationManager.isSynchronizationActive()) {
            TransactionSynchronizationManager.registerSynchronization(new TransactionSynchronization() {
                @Override public void afterCommit() { push.dispatch(id); }
            });
        } else {
            push.dispatch(id);
        }
    }

    public void toRetailer(long retailerId, String type, String title, String body, String refType, Long refId) {
        users("SELECT id FROM users WHERE retailer_id = ? AND status = 'ACTIVE'", retailerId)
                .forEach(u -> toUser(u, type, title, body, refType, refId));
    }

    public void toOwners(String type, String title, String body, String refType, Long refId) {
        users("SELECT id FROM users WHERE role = 'OWNER' AND status = 'ACTIVE'", null)
                .forEach(u -> toUser(u, type, title, body, refType, refId));
    }

    /** True if the same alert was already raised recently (avoids repeating low-stock alerts). */
    public boolean recentlySent(String type, String refType, long refId, int hours) {
        return db.sql("SELECT COUNT(*) FROM notifications WHERE type = ? AND ref_type = ? AND ref_id = ? AND created_at > NOW(3) - INTERVAL ? HOUR")
                .params(type, refType, refId, hours).query(Integer.class).single() > 0;
    }

    public enum Group { ORDERS, PROBLEMS, STOCK, PAYMENTS, RATINGS }

    /** How many are unread in a group, and its newest message. */
    public record GroupSummary(Group group, int unread, String title, LocalDateTime createdAt) {}

    /** The group follows from the type, so older notifications have one too. Everything else is about an order. */
    private static final String GROUP_SQL = """
            CASE WHEN type LIKE 'COMPLAINT%' THEN 'PROBLEMS' WHEN type IN ('RATING', 'LOW_RATING') THEN 'RATINGS'
                 WHEN type LIKE 'PAYMENT%' OR type LIKE 'REFUND%' THEN 'PAYMENTS'
                 WHEN type LIKE 'BATCH%' OR type LIKE 'DISPATCH%' OR type IN ('LOW_STOCK', 'NEAR_EXPIRY', 'RESERVED_STOCK_EXPIRED') THEN 'STOCK'
                 ELSE 'ORDERS' END""";

    public List<GroupSummary> groups(long userId) {
        return db.sql("""
                SELECT grp AS `group`, unread, title, created_at FROM (
                    SELECT grp, title, created_at, SUM(is_read = FALSE) OVER (PARTITION BY grp) AS unread,
                           ROW_NUMBER() OVER (PARTITION BY grp ORDER BY id DESC) AS nr
                    FROM (SELECT id, title, created_at, is_read, %s AS grp FROM notifications WHERE user_id = ?) n
                ) x WHERE nr = 1""".formatted(GROUP_SQL)).param(userId).query(GroupSummary.class).list().stream()
                .sorted(Comparator.comparing(GroupSummary::group)).toList();
    }

    public List<Map<String, Object>> list(long userId, Group group, int limit, int offset) {
        return db.sql("""
                SELECT id, type, title, body, ref_type AS refType, ref_id AS refId, is_read AS isRead, created_at AS createdAt
                FROM notifications WHERE user_id = :u AND (:g IS NULL OR %s = :g) ORDER BY id DESC LIMIT :l OFFSET :o""".formatted(GROUP_SQL))
                .param("u", userId).param("g", group == null ? null : group.name()).param("l", limit).param("o", offset).query().listOfRows();
    }

    public int unread(long userId) {
        return db.sql("SELECT COUNT(*) FROM notifications WHERE user_id = ? AND is_read = FALSE").param(userId).query(Integer.class).single();
    }

    public void markRead(long userId, Long id, Group group) {
        db.sql("UPDATE notifications SET is_read = TRUE WHERE user_id = :u AND (:id IS NULL OR id = :id) AND (:g IS NULL OR %s = :g)".formatted(GROUP_SQL))
                .param("u", userId).param("id", id).param("g", group == null ? null : group.name()).update();
    }

    public void registerDevice(long userId, String token, String platform) {
        db.sql("""
                INSERT INTO device_tokens (user_id, token, platform) VALUES (?,?,?)
                ON DUPLICATE KEY UPDATE user_id = VALUES(user_id), platform = VALUES(platform), last_seen_at = NOW(3)""")
                .params(userId, token, platform).update();
    }

    private List<Long> users(String sql, Long param) {
        var q = db.sql(sql);
        if (param != null) q = q.param(param);
        return q.query(Long.class).list();
    }

    private static String trim(String s, int n) { return s.length() <= n ? s : s.substring(0, n); }
}
