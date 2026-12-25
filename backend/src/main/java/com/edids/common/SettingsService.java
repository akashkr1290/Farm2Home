package com.edids.common;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

/** Business settings (FR-009). The owner sees prices and delivery time; order rules belong to the admin. */
@Service
public class SettingsService {
    private static final Set<String> OWNER_KEYS =
            Set.of("min_order_value", "delivery_charge", "delivery_charge_per_km", "free_delivery_above", "packing_minutes", "minutes_per_km");
    /** Whole minutes with the highest value that makes sense. */
    private static final Map<String, Integer> MINUTES = Map.of("packing_minutes", 180, "minutes_per_km", 60);

    private final JdbcClient db;
    private final Audit audit;

    public SettingsService(JdbcClient db, Audit audit) { this.db = db; this.audit = audit; }

    public String get(String key, String def) {
        return db.sql("SELECT value FROM settings WHERE setting_key = ?").param(key)
                .query(String.class).optional().orElse(def);
    }

    public BigDecimal money(String key, String def) { return new BigDecimal(get(key, def)); }
    public int integer(String key, int def) { return Integer.parseInt(get(key, String.valueOf(def))); }
    public boolean bool(String key, boolean def) { return Boolean.parseBoolean(get(key, String.valueOf(def))); }

    public Map<String, String> all() {
        Map<String, String> m = new LinkedHashMap<>();
        db.sql("SELECT setting_key, value FROM settings ORDER BY setting_key")
                .query(rs -> { m.put(rs.getString(1), rs.getString(2)); });
        return m;
    }

    public Map<String, String> visibleTo(String role) {
        Map<String, String> m = all();
        if (!"ADMIN".equals(role)) m.keySet().retainAll(OWNER_KEYS);
        return m;
    }

    @Transactional
    public void update(Map<String, String> values, long userId, String role) {
        Map<String, String> known = visibleTo(role);
        values.forEach((k, v) -> {
            if (!known.containsKey(k)) throw ApiException.badRequest("Unknown setting: " + k);
            if (v == null || v.isBlank() || v.length() > 500) throw ApiException.badRequest("Invalid value for " + k);
            Integer max = MINUTES.get(k);
            if (max != null && (!v.trim().matches("\\d{1,3}") || Integer.parseInt(v.trim()) > max))
                throw ApiException.badRequest("Enter whole minutes from 0 to " + max);
            db.sql("UPDATE settings SET value = ?, updated_by = ? WHERE setting_key = ?").params(v.trim(), userId, k).update();
            audit.log(userId, "SETTING_UPDATE", k, null, Map.of("value", known.get(k)), Map.of("value", v.trim()));
        });
    }
}
