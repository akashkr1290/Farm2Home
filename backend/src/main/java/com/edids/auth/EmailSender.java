package com.edids.auth;

public interface EmailSender {
    void sendOtp(String email, String name, String otp, boolean passwordReset);
}
