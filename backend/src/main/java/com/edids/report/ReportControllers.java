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
        private final ReportViews views;
        private final SettingsService settings;
        private final org.springframework.jdbc.core.simple.JdbcClient db;

        public Admin(ReportService reports, ReportViews views, SettingsService settings, org.springframework.jdbc.core.simple.JdbcClient db) {
            this.reports = reports; this.views = views; this.settings = settings; this.db = db;
        }

        @GetMapping("/dashboard")
        public Map<String, Object> dashboard() { return reports.dashboard(); }

        @GetMapping("/reports/overview")
        public List<ReportViews.Headline> overview(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                   @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                                   @RequestParam(required = false) Long retailerId) {
            return views.overview(from, to, retailerId, ReportViews.TOPICS);
        }

        @GetMapping("/reports/view/{topic}")
        public ReportViews.View view(@PathVariable String topic, @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                     @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to,
                                     @RequestParam(required = false) Long retailerId) {
            return views.view(topic, from, to, retailerId);
        }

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
        public Map<String, String> settings() { return settings.visibleTo(AuthUser.current().role()); }

        @PutMapping("/settings")
        public Map<String, String> update(@RequestBody Map<String, String> values) {
            AuthUser me = AuthUser.current();
            settings.update(values, me.id(), me.role());
            return settings.visibleTo(me.role());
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
        private static final Set<String> ALLOWED = Set.of("sales", "counter", "cod", "dispatch", "stock", "wastage", "delivery-performance", "ratings", "problems");
        private static final List<String> TOPICS = ReportViews.TOPICS.stream().filter(t -> !t.equals("areas")).toList();
        private final ReportService reports;
        private final ReportViews views;
        public Retailer(ReportService reports, ReportViews views) { this.reports = reports; this.views = views; }

        @GetMapping("/overview")
        public List<ReportViews.Headline> overview(@RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                   @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
            return views.overview(from, to, AuthUser.current().requireRetailer(), TOPICS);
        }

        @GetMapping("/view/{topic}")
        public ReportViews.View view(@PathVariable String topic, @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                     @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
            if (!TOPICS.contains(topic)) throw com.edids.common.ApiException.notFound("Report " + topic);
            return views.view(topic, from, to, AuthUser.current().requireRetailer());
        }

        @GetMapping("/{type}")
        public List<Map<String, Object>> report(@PathVariable String type,
                                                @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
                                                @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
            if (!ALLOWED.contains(type)) throw com.edids.common.ApiException.notFound("Report " + type);
            return reports.report(type, from, to, AuthUser.current().requireRetailer());
        }
    }
}
