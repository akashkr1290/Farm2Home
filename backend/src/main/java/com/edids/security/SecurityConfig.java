package com.edids.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.http.MediaType;
import org.springframework.security.access.hierarchicalroles.RoleHierarchy;
import org.springframework.security.access.hierarchicalroles.RoleHierarchyImpl;
import org.springframework.security.config.annotation.method.configuration.EnableMethodSecurity;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Configuration
@EnableMethodSecurity
public class SecurityConfig {

    @Bean
    SecurityFilterChain chain(HttpSecurity http, JwtService jwt, ObjectMapper om) throws Exception {
        http.csrf(c -> c.disable())
            .cors(c -> c.disable())
            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(a -> a
                .requestMatchers("/api/v1/auth/**", "/api/v1/webhooks/**", "/actuator/health/**",
                        "/v3/api-docs/**", "/swagger-ui/**", "/swagger-ui.html").permitAll()
                .requestMatchers(HttpMethod.GET, "/api/v1/public/**").permitAll()
                .requestMatchers("/actuator/prometheus").permitAll() // only reachable on the internal network (nginx blocks it)
                .requestMatchers("/api/v1/admin/accounts/**", "/api/v1/admin/system", "/api/v1/admin/validity/**", "/api/v1/admin/audit-logs").hasRole("ADMIN")
                .requestMatchers("/api/v1/admin/**").hasAnyRole("OWNER", "FARM_STAFF")
                .requestMatchers("/api/v1/retailer/**").hasRole("RETAILER")
                .requestMatchers("/api/v1/customer/**").hasRole("CUSTOMER")
                .anyRequest().authenticated())
            .exceptionHandling(e -> e
                .authenticationEntryPoint((req, res, ex) -> write(om, res, 401, "UNAUTHENTICATED", "Please log in again", req.getRequestURI()))
                .accessDeniedHandler((req, res, ex) -> write(om, res, 403, "FORBIDDEN", "You do not have access", req.getRequestURI())))
            .addFilterBefore(new JwtAuthFilter(jwt), UsernamePasswordAuthenticationFilter.class);
        return http.build();
    }

    private static void write(ObjectMapper om, jakarta.servlet.http.HttpServletResponse res, int status,
                              String code, String msg, String path) throws java.io.IOException {
        Map<String, Object> b = new LinkedHashMap<>();
        b.put("timestamp", Instant.now().toString());
        b.put("status", status);
        b.put("code", code);
        b.put("message", msg);
        b.put("path", path);
        b.put("details", List.of());
        res.setStatus(status);
        res.setContentType(MediaType.APPLICATION_JSON_VALUE);
        om.writeValue(res.getOutputStream(), b);
    }

    /** The admin can do everything the owner can, and the owner everything the farm staff can. */
    @Bean
    static RoleHierarchy roleHierarchy() { return RoleHierarchyImpl.fromHierarchy("ROLE_ADMIN > ROLE_OWNER > ROLE_FARM_STAFF"); }

    @Bean
    PasswordEncoder passwordEncoder() { return new BCryptPasswordEncoder(11); }
}
