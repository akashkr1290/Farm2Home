package com.edids.customer;

import com.edids.common.ApiException;
import com.edids.order.AssignmentService;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.bind.annotation.*;

import java.math.BigDecimal;
import java.util.List;
import java.util.Map;

/** Customer profile and delivery addresses (FR-022). */
@RestController
@RequestMapping("/api/v1/customer")
public class CustomerController {
    private final JdbcClient db;
    private final AssignmentService assign;

    public CustomerController(JdbcClient db, AssignmentService assign) { this.db = db; this.assign = assign; }

    public record ProfileReq(@NotBlank @Size(max = 100) String fullName, @Email @Size(max = 120) String email,
                             @Pattern(regexp = "hi|en") String preferredLanguage) {}

    public record AddressReq(@Size(max = 30) String label, @NotBlank @Size(max = 200) String addressLine1,
                             @Size(max = 200) String addressLine2, @Size(max = 100) String landmark, @Size(max = 100) String locality,
                             @NotBlank @Size(max = 60) String city, @Pattern(regexp = "^([0-9]{6})?$") String pincode,
                             @NotNull @DecimalMin("-90") @DecimalMax("90") BigDecimal latitude,
                             @NotNull @DecimalMin("-180") @DecimalMax("180") BigDecimal longitude, Boolean isDefault) {
        /** Villages on the map may have no PIN code. */
        public AddressReq { pincode = pincode == null ? "" : pincode; }
    }

    @GetMapping("/profile")
    public Map<String, Object> profile() {
        return db.sql("SELECT id, full_name AS fullName, mobile, email, email_verified AS emailVerified, preferred_language AS preferredLanguage FROM users WHERE id = ?")
                .param(AuthUser.current().id()).query().singleRow();
    }

    /** A confirmed email is used to log in and to reset the password, so it is not changed here. */
    @PutMapping("/profile")
    public Map<String, Object> update(@Valid @RequestBody ProfileReq r) {
        db.sql("UPDATE users SET full_name = ?, email = IF(email_verified, email, ?), preferred_language = COALESCE(?, preferred_language) WHERE id = ?")
                .params(r.fullName().trim(), r.email(), r.preferredLanguage(), AuthUser.current().id()).update();
        return profile();
    }

    @GetMapping("/addresses")
    public List<Map<String, Object>> addresses() {
        List<Map<String, Object>> rows = db.sql("""
                SELECT a.id, a.label, a.address_line1 AS addressLine1, a.address_line2 AS addressLine2, a.landmark, a.locality, a.city,
                       a.pincode, a.latitude, a.longitude, a.is_default AS isDefault
                FROM customer_addresses a WHERE a.user_id = ? AND a.is_deleted = FALSE ORDER BY a.is_default DESC, a.id DESC""")
                .param(AuthUser.current().id()).query().listOfRows();
        for (Map<String, Object> a : rows) {
            a.put("serviceable", !assign.eligible(((Number) a.get("latitude")).doubleValue(),
                    ((Number) a.get("longitude")).doubleValue(), false).isEmpty());
        }
        return rows;
    }

    @PostMapping("/addresses")
    @ResponseStatus(HttpStatus.CREATED)
    @Transactional
    public Map<String, Object> add(@Valid @RequestBody AddressReq r) {
        long uid = AuthUser.current().id();
        int count = db.sql("SELECT COUNT(*) FROM customer_addresses WHERE user_id = ? AND is_deleted = FALSE").param(uid).query(Integer.class).single();
        if (count >= 10) throw ApiException.unprocessable("ADDRESS_LIMIT", "You can save up to 10 addresses");
        boolean def = count == 0 || Boolean.TRUE.equals(r.isDefault());
        if (def) db.sql("UPDATE customer_addresses SET is_default = FALSE WHERE user_id = ?").param(uid).update();
        var kh = new GeneratedKeyHolder();
        db.sql("""
                INSERT INTO customer_addresses (user_id, label, address_line1, address_line2, landmark, locality, city, pincode, latitude, longitude, is_default)
                VALUES (?,?,?,?,?,?,?,?,?,?,?)""")
                .params(uid, r.label(), r.addressLine1(), r.addressLine2(), r.landmark(), r.locality(), r.city(), r.pincode(),
                        r.latitude(), r.longitude(), def).update(kh);
        long id = kh.getKey().longValue();
        return addresses().stream().filter(m -> ((Number) m.get("id")).longValue() == id).findFirst().orElseThrow();
    }

    @PutMapping("/addresses/{id}")
    @Transactional
    public Map<String, Object> edit(@PathVariable long id, @Valid @RequestBody AddressReq r) {
        long uid = AuthUser.current().id();
        if (Boolean.TRUE.equals(r.isDefault())) db.sql("UPDATE customer_addresses SET is_default = FALSE WHERE user_id = ?").param(uid).update();
        int n = db.sql("""
                UPDATE customer_addresses SET label=?, address_line1=?, address_line2=?, landmark=?, locality=?, city=?, pincode=?,
                    latitude=?, longitude=?, is_default = IF(? IS NULL, is_default, ?)
                WHERE id = ? AND user_id = ? AND is_deleted = FALSE""")
                .params(r.label(), r.addressLine1(), r.addressLine2(), r.landmark(), r.locality(), r.city(), r.pincode(),
                        r.latitude(), r.longitude(), r.isDefault(), r.isDefault(), id, uid).update();
        if (n == 0) throw ApiException.notFound("Address");
        return addresses().stream().filter(m -> ((Number) m.get("id")).longValue() == id).findFirst().orElseThrow();
    }

    @DeleteMapping("/addresses/{id}")
    public ResponseEntity<Void> delete(@PathVariable long id) {
        int n = db.sql("UPDATE customer_addresses SET is_deleted = TRUE, is_default = FALSE WHERE id = ? AND user_id = ?")
                .params(id, AuthUser.current().id()).update();
        if (n == 0) throw ApiException.notFound("Address");
        return ResponseEntity.noContent().build();
    }
}
