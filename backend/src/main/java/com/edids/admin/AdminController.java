package com.edids.admin;

import com.edids.auth.StaffAccounts;
import com.edids.geo.GoogleMaps;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.bind.annotation.*;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Technical controls that only the admin has (SecurityConfig limits these paths to ADMIN). */
@RestController
@RequestMapping("/api/v1/admin")
public class AdminController {
    private final StaffAccounts accounts;
    private final JdbcClient db;
    private final Map<String, Boolean> services = new LinkedHashMap<>();

    public AdminController(StaffAccounts accounts, JdbcClient db, GoogleMaps maps,
                           @Value("${edids.email.brevo.api-key:}") String email,
                           @Value("${edids.razorpay.key-id:}") String razorpay,
                           @Value("${edids.fcm.project-id:}") String push,
                           @Value("${edids.sms.provider:log}") String sms) {
        this.accounts = accounts; this.db = db;
        services.put("email", !email.isBlank());
        services.put("maps", maps.enabled());
        services.put("payments", !razorpay.isBlank());
        services.put("push", !push.isBlank());
        services.put("sms", !"log".equalsIgnoreCase(sms));
    }

    /** Which outside services are set up. The keys stay on the server and are never sent. */
    @GetMapping("/system")
    public Map<String, Boolean> system() { return services; }

    @GetMapping("/accounts")
    public List<StaffAccounts.Account> list() { return accounts.list(); }

    @PostMapping("/accounts")
    @ResponseStatus(HttpStatus.CREATED)
    public StaffAccounts.Account create(@Valid @RequestBody StaffAccounts.NewAccount r) { return accounts.create(r, me()); }

    @PostMapping("/accounts/{id}/enable")
    public StaffAccounts.Account enable(@PathVariable long id) { return accounts.setActive(id, true, me()); }

    @PostMapping("/accounts/{id}/disable")
    public StaffAccounts.Account disable(@PathVariable long id) { return accounts.setActive(id, false, me()); }

    @PostMapping("/accounts/{id}/password")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void password(@PathVariable long id, @Valid @RequestBody StaffAccounts.PasswordReq r) {
        accounts.resetPassword(id, r.password(), me());
    }

    /** Who changed what, newest first. */
    @GetMapping("/audit-logs")
    public List<Map<String, Object>> audit(@RequestParam(required = false) String entity) {
        return db.sql("""
                SELECT a.id, a.user_id AS userId, u.full_name AS userName, a.action, a.entity, a.entity_id AS entityId,
                       a.old_value AS oldValue, a.new_value AS newValue, a.created_at AS createdAt
                FROM audit_logs a LEFT JOIN users u ON u.id = a.user_id
                WHERE (:e IS NULL OR a.entity = :e) ORDER BY a.id DESC LIMIT 200""").param("e", entity).query().listOfRows();
    }

    private static long me() { return AuthUser.current().id(); }
}
