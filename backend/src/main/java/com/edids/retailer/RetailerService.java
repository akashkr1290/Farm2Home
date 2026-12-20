package com.edids.retailer;

import com.edids.common.ApiException;
import com.edids.common.Audit;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.LocalTime;
import java.util.List;
import java.util.Map;

@Service
public class RetailerService {
    private final JdbcClient db;
    private final Audit audit;
    private final PasswordEncoder encoder;

    public RetailerService(JdbcClient db, Audit audit, PasswordEncoder encoder) {
        this.db = db; this.audit = audit; this.encoder = encoder;
    }

    public record Retailer(long id, String code, String shopName, String contactPerson, String contactMobile, String address,
                           String pincode, BigDecimal latitude, BigDecimal longitude, BigDecimal serviceRadiusKm,
                           LocalTime openingTime, LocalTime closingTime, boolean autoAccept, String status) {}

    public record RetailerReq(@NotBlank @Size(max = 120) String shopName,
                              @NotBlank @Size(max = 100) String contactPerson,
                              @NotBlank @Pattern(regexp = "^[6-9][0-9]{9}$") String contactMobile,
                              @NotBlank @Size(max = 300) String address,
                              @NotBlank @Pattern(regexp = "^[0-9]{6}$") String pincode,
                              @NotNull @DecimalMin("-90") @DecimalMax("90") BigDecimal latitude,
                              @NotNull @DecimalMin("-180") @DecimalMax("180") BigDecimal longitude,
                              @NotNull @DecimalMin("0.5") @DecimalMax("25") BigDecimal serviceRadiusKm,
                              @NotNull LocalTime openingTime,
                              @NotNull LocalTime closingTime,
                              Boolean autoAccept,
                              @Pattern(regexp = "ACTIVE|INACTIVE") String status) {}

    public record Area(@NotBlank @Pattern(regexp = "^[0-9]{6}$") String pincode, @Size(max = 100) String locality) {}

    public record UserReq(@NotBlank @Size(max = 100) String fullName,
                          @NotBlank @Pattern(regexp = "^[6-9][0-9]{9}$") String mobile,
                          @Size(min = 8, max = 100) String password) {}

    static final String COLS = """
            id, code, shop_name, contact_person, contact_mobile, address, pincode, latitude, longitude,
            service_radius_km, opening_time, closing_time, auto_accept, status""";

    public List<Retailer> list() {
        return db.sql("SELECT " + COLS + " FROM retailers ORDER BY code").query(Retailer.class).list();
    }

    public Retailer get(long id) {
        return db.sql("SELECT " + COLS + " FROM retailers WHERE id = ?").param(id).query(Retailer.class).optional()
                .orElseThrow(() -> ApiException.notFound("Retailer"));
    }

    @Transactional
    public Retailer create(RetailerReq r, long userId) {
        var kh = new GeneratedKeyHolder();
        db.sql("""
                INSERT INTO retailers (code, shop_name, contact_person, contact_mobile, address, pincode, latitude, longitude,
                    service_radius_km, opening_time, closing_time, auto_accept, status)
                VALUES (CONCAT('TMP-', UUID_SHORT()),?,?,?,?,?,?,?,?,?,?,?,?)""")
                .params(r.shopName(), r.contactPerson(), r.contactMobile(), r.address(), r.pincode(), r.latitude(),
                        r.longitude(), r.serviceRadiusKm(), r.openingTime(), r.closingTime(),
                        Boolean.TRUE.equals(r.autoAccept()), r.status() == null ? "ACTIVE" : r.status())
                .update(kh);
        long id = kh.getKey().longValue();
        db.sql("UPDATE retailers SET code = ? WHERE id = ?").params(String.format("RT-%03d", id), id).update();
        // the shop's own pincode is served by default
        db.sql("INSERT INTO retailer_service_areas (retailer_id, pincode) VALUES (?, ?)").params(id, r.pincode()).update();
        audit.log(userId, "RETAILER_CREATE", "retailer", id, null, r);
        return get(id);
    }

    @Transactional
    public Map<String, Object> update(long id, RetailerReq r, long userId) {
        Retailer old = get(id);
        String newStatus = r.status() == null ? old.status() : r.status();
        db.sql("""
                UPDATE retailers SET shop_name=?, contact_person=?, contact_mobile=?, address=?, pincode=?, latitude=?, longitude=?,
                    service_radius_km=?, opening_time=?, closing_time=?, auto_accept=?, status=? WHERE id=?""")
                .params(r.shopName(), r.contactPerson(), r.contactMobile(), r.address(), r.pincode(), r.latitude(), r.longitude(),
                        r.serviceRadiusKm(), r.openingTime(), r.closingTime(),
                        r.autoAccept() == null ? old.autoAccept() : r.autoAccept(), newStatus, id)
                .update();
        audit.log(userId, "RETAILER_UPDATE", "retailer", id, old, r);
        List<String> openOrders = List.of();
        if ("INACTIVE".equals(newStatus)) {
            // FR-004: warn about open orders that must be reassigned
            openOrders = db.sql("""
                    SELECT order_no FROM orders WHERE retailer_id = ?
                    AND status IN ('CONFIRMED','ACCEPTED_BY_RETAILER','PREPARING','OUT_FOR_DELIVERY')""")
                    .param(id).query(String.class).list();
        }
        return Map.of("retailer", get(id), "openOrdersToReassign", openOrders);
    }

    public List<Map<String, Object>> areas(long id) {
        return db.sql("SELECT pincode, locality, is_active AS active FROM retailer_service_areas WHERE retailer_id = ? ORDER BY pincode")
                .param(id).query().listOfRows();
    }

    @Transactional
    public List<Map<String, Object>> replaceAreas(long id, List<@Valid Area> areas, long userId) {
        get(id);
        db.sql("DELETE FROM retailer_service_areas WHERE retailer_id = ?").param(id).update();
        for (Area a : areas) {
            db.sql("INSERT IGNORE INTO retailer_service_areas (retailer_id, pincode, locality) VALUES (?,?,?)")
                    .params(id, a.pincode(), a.locality() == null ? "" : a.locality().trim()).update();
        }
        audit.log(userId, "RETAILER_AREAS", "retailer", id, null, areas);
        return areas(id);
    }

    @Transactional
    public Map<String, Object> addUser(long retailerId, UserReq r, long userId) {
        get(retailerId);
        var kh = new GeneratedKeyHolder();
        db.sql("INSERT INTO users (role, full_name, mobile, password_hash, retailer_id) VALUES ('RETAILER',?,?,?,?)")
                .params(r.fullName(), r.mobile(), r.password() == null ? null : encoder.encode(r.password()), retailerId)
                .update(kh);
        audit.log(userId, "RETAILER_USER_CREATE", "user", kh.getKey().longValue(), null, Map.of("mobile", r.mobile()));
        return Map.of("userId", kh.getKey().longValue(), "mobile", r.mobile(), "loginWith", r.password() == null ? "OTP" : "OTP or password");
    }

    public List<Map<String, Object>> users(long retailerId) {
        return db.sql("SELECT id, full_name AS fullName, mobile, status FROM users WHERE retailer_id = ? ORDER BY id")
                .param(retailerId).query().listOfRows();
    }
}
