package com.edids.notification;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Map;

@Component
public class PushDispatcher {
    private final JdbcClient db;
    private final FcmClient fcm;

    public PushDispatcher(JdbcClient db, FcmClient fcm) { this.db = db; this.fcm = fcm; }

    record N(long id, long userId, String type, String title, String body, String refType, Long refId) {}

    @Async
    public void dispatch(long notificationId) {
        N n = db.sql("SELECT id, user_id, type, title, body, ref_type, ref_id FROM notifications WHERE id = ?")
                .param(notificationId).query(N.class).optional().orElse(null);
        if (n == null) return;
        List<String> tokens = db.sql("SELECT token FROM device_tokens WHERE user_id = ?").param(n.userId()).query(String.class).list();
        boolean ok = false;
        boolean urgent = NotificationService.URGENT.contains(n.type());
        Map<String, String> data = Map.of("type", n.type(), "refType", String.valueOf(n.refType()), "refId", String.valueOf(n.refId()),
                "notificationId", String.valueOf(n.id()));
        for (String t : tokens) {
            FcmClient.Result r = FcmClient.Result.FAILED;
            for (int attempt = 0; attempt < 3 && r == FcmClient.Result.FAILED; attempt++) r = fcm.send(t, n.title(), n.body(), data, urgent);
            if (r == FcmClient.Result.SENT) ok = true;
            if (r == FcmClient.Result.INVALID_TOKEN) db.sql("DELETE FROM device_tokens WHERE token = ?").param(t).update();
        }
        db.sql("UPDATE notifications SET send_status = ?, sent_at = IF(? = 'SENT', NOW(3), NULL) WHERE id = ?")
                .params(ok ? "SENT" : "FAILED", ok ? "SENT" : "FAILED", n.id()).update();
    }
}
