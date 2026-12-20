package com.edids.payment;

import com.edids.common.Page;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

public class PaymentControllers {

    public record VerifyReq(@NotBlank String razorpayOrderId, @NotBlank String razorpayPaymentId, @NotBlank String razorpaySignature) {}

    @RestController
    @RequestMapping("/api/v1/customer")
    public static class Customer {
        private final PaymentService svc;
        public Customer(PaymentService svc) { this.svc = svc; }

        @PostMapping("/orders/{id}/payments")
        public Map<String, Object> start(@PathVariable long id) { return svc.startOnline(AuthUser.current().id(), id); }

        @PostMapping("/payments/verify")
        public Map<String, Object> verify(@Valid @RequestBody VerifyReq r) {
            return svc.verifyCheckout(AuthUser.current().id(), r.razorpayOrderId(), r.razorpayPaymentId(), r.razorpaySignature());
        }
    }

    @RestController
    @RequestMapping("/api/v1/webhooks")
    public static class Webhook {
        private final PaymentService svc;
        public Webhook(PaymentService svc) { this.svc = svc; }

        @PostMapping("/razorpay")
        public ResponseEntity<Void> razorpay(@RequestBody String body,
                                             @RequestHeader(value = "X-Razorpay-Signature", required = false) String sig,
                                             @RequestHeader(value = "X-Razorpay-Event-Id", required = false) String eventId) {
            svc.webhook(body, sig, eventId);
            return ResponseEntity.ok().build();
        }
    }

    @RestController
    @RequestMapping("/api/v1/admin/payments")
    @PreAuthorize("hasRole('OWNER')")
    public static class Admin {
        private final PaymentService svc;
        public Admin(PaymentService svc) { this.svc = svc; }

        @GetMapping
        public List<Map<String, Object>> list(@RequestParam(required = false) String status, @RequestParam(required = false) String method,
                                              @RequestParam(required = false) Long retailerId,
                                              @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
            int l = Page.limit(size);
            return svc.list(status, method, retailerId, l, Page.offset(page, l));
        }

        @PostMapping("/{id}/refund")
        public ResponseEntity<Void> refund(@PathVariable long id) {
            svc.retryRefund(id);
            return ResponseEntity.noContent().build();
        }
    }
}
