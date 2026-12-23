package com.edids.auth;

import com.edids.common.ApiException;
import com.edids.common.Audit;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Map;

/** Logins of the owner, farm staff and shops, managed by the admin. Admin accounts themselves are never changed here. */
@Service
public class StaffAccounts {
    private final JdbcClient db;
    private final PasswordEncoder encoder;
    private final Audit audit;

    public StaffAccounts(JdbcClient db, PasswordEncoder encoder, Audit audit) {
        this.db = db; this.encoder = encoder; this.audit = audit;
    }

    public record Account(long id, String role, String fullName, String mobile, String email, String status, String shopName) {}

    public record NewAccount(@NotNull @Pattern(regexp = "OWNER|FARM_STAFF") String role,
                             @NotBlank @Size(max = 100) String fullName,
                             @NotNull @Pattern(regexp = AuthDtos.MOBILE) String mobile,
                             @Email @Size(max = 120) String email,
                             @NotNull @Size(min = 8, max = 72) String password) {}

    public record PasswordReq(@NotNull @Size(min = 8, max = 72) String password) {}

    private static final String SELECT = """
            SELECT u.id, u.role, u.full_name, u.mobile, u.login_email AS email, u.status, r.shop_name
            FROM users u LEFT JOIN retailers r ON r.id = u.retailer_id
            WHERE u.role IN ('OWNER','FARM_STAFF','RETAILER')""";

    public List<Account> list() {
        return db.sql(SELECT + " ORDER BY FIELD(u.role, 'OWNER', 'FARM_STAFF', 'RETAILER'), u.id").query(Account.class).list();
    }

    @Transactional
    public Account create(NewAccount r, long adminId) {
        if (db.sql("SELECT COUNT(*) FROM users WHERE mobile = ? AND role = ?").params(r.mobile(), r.role()).query(Integer.class).single() > 0) {
            throw ApiException.conflict("MOBILE_TAKEN", "This mobile number already has a login for this role");
        }
        String email = AccountService.normalize(r.email());
        var kh = new GeneratedKeyHolder();
        // the admin vouches for the email, so it needs no confirmation
        db.sql("INSERT INTO users (role, full_name, mobile, email, email_verified, password_hash) VALUES (?,?,?,?,?,?)")
                .params(r.role(), r.fullName().trim(), r.mobile(), email, email != null, encoder.encode(r.password())).update(kh);
        long id = kh.getKey().longValue();
        audit.log(adminId, "ACCOUNT_CREATE", "user", id, null, Map.of("role", r.role(), "mobile", r.mobile()));
        return get(id);
    }

    @Transactional
    public Account setActive(long id, boolean active, long adminId) {
        Account old = get(id);
        db.sql("UPDATE users SET status = ? WHERE id = ?").params(active ? "ACTIVE" : "INACTIVE", id).update();
        if (!active) logOut(id);
        audit.log(adminId, active ? "ACCOUNT_ENABLE" : "ACCOUNT_DISABLE", "user", id, Map.of("status", old.status()), null);
        return get(id);
    }

    @Transactional
    public void resetPassword(long id, String password, long byUser) {
        get(id);
        db.sql("UPDATE users SET password_hash = ?, failed_login_count = 0, locked_until = NULL WHERE id = ?")
                .params(encoder.encode(password), id).update();
        logOut(id);
        audit.log(byUser, "PASSWORD_RESET", "user", id, null, null);
    }

    /** The owner may do this too, but only for logins of a shop. */
    @Transactional
    public void resetShopPassword(long retailerId, long userId, String password, long byUser) {
        if (db.sql("SELECT COUNT(*) FROM users WHERE id = ? AND retailer_id = ? AND role = 'RETAILER'").params(userId, retailerId)
                .query(Integer.class).single() == 0) throw ApiException.notFound("Shop login");
        resetPassword(userId, password, byUser);
    }

    private Account get(long id) {
        return db.sql(SELECT + " AND u.id = ?").param(id).query(Account.class).optional()
                .orElseThrow(() -> ApiException.notFound("Account"));
    }

    private void logOut(long id) {
        db.sql("UPDATE refresh_tokens SET revoked = TRUE WHERE user_id = ? AND revoked = FALSE").param(id).update();
    }
}
