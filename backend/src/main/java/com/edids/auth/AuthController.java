package com.edids.auth;

import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

@RestController
@RequestMapping("/api/v1/auth")
public class AuthController {
    private final AuthService auth;
    private final AccountService accounts;

    public AuthController(AuthService auth, AccountService accounts) { this.auth = auth; this.accounts = accounts; }

    /** What the login screens can offer. */
    @GetMapping("/options")
    public Map<String, Object> options() { return Map.of("sms", accounts.smsEnabled()); }

    @PostMapping("/otp/send")
    public Map<String, Object> send(@Valid @RequestBody AuthDtos.OtpSend req) {
        auth.sendOtp(req);
        return sent();
    }

    /** Sends the code; the account is created by /register/verify. */
    @PostMapping("/register")
    public Map<String, Object> register(@Valid @RequestBody AuthDtos.Register req) {
        accounts.register(req);
        return sent();
    }

    @PostMapping("/register/verify")
    public AuthDtos.Tokens confirm(@Valid @RequestBody AuthDtos.RegisterVerify req) { return accounts.confirmRegistration(req); }

    @PostMapping("/password/forgot")
    public Map<String, Object> forgot(@Valid @RequestBody AuthDtos.ForgotPassword req) {
        accounts.forgotPassword(req);
        return sent();
    }

    @PostMapping("/password/reset")
    public ResponseEntity<Void> reset(@Valid @RequestBody AuthDtos.ResetPassword req) {
        accounts.resetPassword(req);
        return ResponseEntity.noContent().build();
    }

    private static Map<String, Object> sent() {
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
