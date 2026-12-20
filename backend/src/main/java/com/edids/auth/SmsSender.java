package com.edids.auth;

public interface SmsSender {
    void sendOtp(String mobile, String otp);
    void send(String mobile, String text);
}
