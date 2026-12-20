package com.edids.auth;

import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

@RestController
@RequestMapping("/api/v1/auth")
public class AuthController {
    private final AuthService auth;

    public AuthController(AuthService auth) { this.auth = auth; }

    @PostMapping("/otp/send")
    public Map<String, Object> send(@Valid @RequestBody AuthDtos.OtpSend req) {
        auth.sendOtp(req);
        return Map.of("sent", true, "expiresInSeconds", AuthService.OTP_TTL_MIN * 60, "resendAfterSeconds", AuthService.OTP_RESEND_SEC);
    }

    @PostMapping("/otp/verify")
    public AuthDtos.Tokens verify(@Valid @RequestBody AuthDtos.OtpVerify req) { return auth.verifyOtp(req); }

    @PostMapping("/login")
    public AuthDtos.Tokens login(@Valid @RequestBody AuthDtos.PasswordLogin req) { return auth.passwordLogin(req); }

    @PostMapping("/refresh")
    public AuthDtos.Tokens refresh(@Valid @RequestBody AuthDtos.Refresh req) { return auth.refresh(req.refreshToken()); }

    @PostMapping("/logout")
    public ResponseEntity<Void> logout(@Valid @RequestBody AuthDtos.Refresh req) {
        auth.logout(req.refreshToken());
        return ResponseEntity.noContent().build();
    }
}
