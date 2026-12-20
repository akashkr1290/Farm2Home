package com.edids.security;

import com.edids.common.ApiException;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;

/** The authenticated caller, taken from the JWT. */
public record AuthUser(long id, String role, Long retailerId) {

    public static AuthUser current() {
        Authentication a = SecurityContextHolder.getContext().getAuthentication();
        if (a == null || !(a.getPrincipal() instanceof AuthUser u)) {
            throw new ApiException(org.springframework.http.HttpStatus.UNAUTHORIZED, "UNAUTHENTICATED", "Please log in again");
        }
        return u;
    }

    /** Retailer id of a retailer user; any other role is rejected (BR-30). */
    public long requireRetailer() {
        if (!"RETAILER".equals(role) || retailerId == null) throw ApiException.forbidden();
        return retailerId;
    }
}
