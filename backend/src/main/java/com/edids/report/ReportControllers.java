package com.edids.report;

import com.edids.common.SettingsService;
import com.edids.security.AuthUser;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.Set;

public class ReportControllers {

    @RestController
    @RequestMapping("/api/v1/admin")
    @PreAuthorize("hasRole('OWNER')")
    public static class Admin {
        private final ReportService reports;
        private final SettingsService settings;
        private final org.springframework.jdbc.core.simple.JdbcClient db;

        public Admin(ReportService reports, SettingsService settings, org.springframework.jdbc.core.simple.JdbcClient db) {
            this.reports = reports; this.settings = settings; this.db = db;
        }

        @GetMapping("/dashboard")
        public Map<String, Object> dashboard() { return reports.dashboard(); }

        @GetMapping("/reports/{type}")
        public ResponseEntity<?> report(@PathVariable String type,
                                        @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                        @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                        @RequestParam(required = false) Long retailerId,
                                        @RequestParam(required = false, defaultValue = "json") String format) {
            List<Map<String, Object>> rows = reports.report(type, from, to, retailerId);
            if ("csv".equals(format)) {
                return ResponseEntity.ok().contentType(new MediaType("text", "csv"))
                        .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"" + type + "_" + from + "_" + to + ".csv\"")
                        .body(ReportService.toCsv(rows));
            }
            return ResponseEntity.ok(rows);
        }

        @GetMapping("/settings")
        public Map<String, String> settings() { return settings.all(); }

        @PutMapping("/settings")
        public Map<String, String> update(@RequestBody Map<String, String> values) {
            settings.update(values, AuthUser.current().id());
            return settings.all();
        }

        @GetMapping("/audit-logs")
        public List<Map<String, Object>> audit(@RequestParam(required = false) String entity) {
            return db.sql("SELECT id, user_id AS userId, action, entity, entity_id AS entityId, old_value AS oldValue, new_value AS newValue, created_at AS createdAt FROM audit_logs WHERE (:e IS NULL OR entity = :e) ORDER BY id DESC LIMIT 200")
                    .param("e", entity).query().listOfRows();
        }

        @GetMapping("/customers")
        public List<Map<String, Object>> customers(@RequestParam(required = false) String q) {
            return db.sql("""
                    SELECT u.id, u.full_name AS fullName, u.mobile, u.created_at AS createdAt,
                           (SELECT COUNT(*) FROM orders o WHERE o.customer_id = u.id) AS orders
                    FROM users u WHERE u.role = 'CUSTOMER' AND (:q IS NULL OR u.mobile LIKE CONCAT('%', :q, '%') OR u.full_name LIKE CONCAT('%', :q, '%'))
                    ORDER BY u.id DESC LIMIT 100""").param("q", q).query().listOfRows();
        }
    }

    @RestController
    @RequestMapping("/api/v1/retailer/reports")
    public static class Retailer {
        private static final Set<String> ALLOWED = Set.of("sales", "cod", "dispatch", "wastage", "delivery-performance");
        private final ReportService reports;
        public Retailer(ReportService reports) { this.reports = reports; }

        @GetMapping("/{type}")
        public List<Map<String, Object>> report(@PathVariable String type,
                                                @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
            if (!ALLOWED.contains(type)) throw com.edids.common.ApiException.notFound("Report " + type);
            return reports.report(type, from, to, AuthUser.current().requireRetailer());
        }
    }
}
