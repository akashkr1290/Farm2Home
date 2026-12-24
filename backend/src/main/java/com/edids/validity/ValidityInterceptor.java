package com.edids.validity;

import com.edids.common.ApiException;
import com.edids.security.AuthUser;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.servlet.HandlerInterceptor;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

import java.util.Set;

/** Locks the owner, the farm staff and the shops after the last day. Shops keep the calls that finish their open orders. */
@Configuration
public class ValidityInterceptor implements HandlerInterceptor, WebMvcConfigurer {
    private static final Set<String> LOCKED_ROLES = Set.of("OWNER", "FARM_STAFF", "RETAILER");
    private final AppValidity validity;

    public ValidityInterceptor(AppValidity validity) { this.validity = validity; }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(this).addPathPatterns("/api/v1/admin/**", "/api/v1/retailer/**")
                .excludePathPatterns("/api/v1/retailer/orders", "/api/v1/retailer/orders/**");
    }

    @Override
    public boolean preHandle(HttpServletRequest req, HttpServletResponse res, Object handler) {
        var auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth != null && auth.getPrincipal() instanceof AuthUser u && LOCKED_ROLES.contains(u.role()) && validity.ended())
            throw new ApiException(HttpStatus.FORBIDDEN, "APP_ENDED", "The app plan has ended. Please call the admin.");
        return true;
    }
}
