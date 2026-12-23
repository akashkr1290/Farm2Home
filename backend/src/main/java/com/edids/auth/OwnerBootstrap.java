package com.edids.auth;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

/** Creates the first owner and the admin from environment variables when they do not exist. */
@Component
public class OwnerBootstrap implements ApplicationRunner {
    private static final Logger log = LoggerFactory.getLogger(OwnerBootstrap.class);
    private final JdbcClient db;
    private final PasswordEncoder encoder;
    private final String mobile, password, name, email, adminMobile, adminEmail;

    public OwnerBootstrap(JdbcClient db, PasswordEncoder encoder,
                          @Value("${edids.bootstrap.owner-mobile:}") String mobile,
                          @Value("${edids.bootstrap.owner-password:}") String password,
                          @Value("${edids.bootstrap.owner-name:Farm Owner}") String name,
                          @Value("${edids.bootstrap.owner-email:}") String email,
                          @Value("${edids.bootstrap.admin-mobile:}") String adminMobile,
                          @Value("${edids.bootstrap.admin-email:}") String adminEmail) {
        this.db = db; this.encoder = encoder; this.mobile = mobile; this.password = password; this.name = name;
        this.email = email.trim(); this.adminMobile = adminMobile.trim(); this.adminEmail = adminEmail.trim();
    }

    @Override
    public void run(ApplicationArguments args) {
        createAdmin();
        createOwner();
    }

    /** The admin starts without a password and sets one with "Forgot password", so it never passes through a terminal. */
    private void createAdmin() {
        if (adminMobile.isBlank() || adminEmail.isBlank()) return;
        if (db.sql("SELECT COUNT(*) FROM users WHERE role = 'ADMIN'").query(Integer.class).single() > 0) return;
        db.sql("INSERT INTO users (role, full_name, mobile, email, email_verified) VALUES ('ADMIN', 'Admin', ?, ?, TRUE)")
                .params(adminMobile, adminEmail).update();
        log.info("Admin account created; set its password in the app with \"Forgot password\"");
    }

    private void createOwner() {
        int owners = db.sql("SELECT COUNT(*) FROM users WHERE role = 'OWNER'").query(Integer.class).single();
        if (owners > 0) {
            addRecoveryEmail();
            return;
        }
        if (mobile.isBlank()) return;
        if (password.length() < 10) {
            log.error("OWNER_PASSWORD must be at least 10 characters; owner not created");
            return;
        }
        db.sql("INSERT INTO users (role, full_name, mobile, password_hash) VALUES ('OWNER', ?, ?, ?)")
                .params(name, mobile, encoder.encode(password)).update();
        log.info("Owner account created for mobile ending {}", mobile.substring(mobile.length() - 4));
        addRecoveryEmail();
    }

    /** OWNER_EMAIL lets the owner reset a forgotten password. Set by the server admin, so it needs no confirmation. */
    private void addRecoveryEmail() {
        if (email.isBlank() || mobile.isBlank()) return;
        db.sql("UPDATE users SET email = ?, email_verified = TRUE WHERE role = 'OWNER' AND mobile = ? AND email_verified = FALSE")
                .params(email, mobile).update();
    }
}
