package com.edids.auth;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

/** Creates the first owner account from environment variables when none exists. */
@Component
public class OwnerBootstrap implements ApplicationRunner {
    private static final Logger log = LoggerFactory.getLogger(OwnerBootstrap.class);
    private final JdbcClient db;
    private final PasswordEncoder encoder;
    private final String mobile, password, name, email;

    public OwnerBootstrap(JdbcClient db, PasswordEncoder encoder,
                          @Value("${edids.bootstrap.owner-mobile:}") String mobile,
                          @Value("${edids.bootstrap.owner-password:}") String password,
                          @Value("${edids.bootstrap.owner-name:Farm Owner}") String name,
                          @Value("${edids.bootstrap.owner-email:}") String email) {
        this.db = db; this.encoder = encoder; this.mobile = mobile; this.password = password; this.name = name;
        this.email = email.trim();
    }

    @Override
    public void run(ApplicationArguments args) {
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
