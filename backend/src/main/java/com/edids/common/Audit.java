package com.edids.common;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;

@Component
public class Audit {
    private final JdbcClient db;
    private final ObjectMapper json;

    public Audit(JdbcClient db, ObjectMapper json) { this.db = db; this.json = json; }

    public void log(Long userId, String action, String entity, Long entityId, Object oldVal, Object newVal) {
        db.sql("INSERT INTO audit_logs (user_id, action, entity, entity_id, old_value, new_value) VALUES (?,?,?,?,?,?)")
                .params(userId, action, entity, entityId, toJson(oldVal), toJson(newVal)).update();
    }

    private String toJson(Object o) {
        if (o == null) return null;
        try { return json.writeValueAsString(o); } catch (Exception e) { return null; }
    }
}
