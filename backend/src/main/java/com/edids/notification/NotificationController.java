package com.edids.notification;

import com.edids.common.Page;
import com.edids.security.AuthUser;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

/** Notification list and device registration for every logged-in role. */
@RestController
@RequestMapping("/api/v1/me")
public class NotificationController {
    private final NotificationService svc;

    public NotificationController(NotificationService svc) { this.svc = svc; }

    public record DeviceReq(@NotBlank @Size(max = 255) String token, @Pattern(regexp = "ANDROID|IOS") String platform) {}

    @PostMapping("/devices")
    public ResponseEntity<Void> device(@Valid @RequestBody DeviceReq r) {
        svc.registerDevice(AuthUser.current().id(), r.token(), r.platform() == null ? "ANDROID" : r.platform());
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/notifications")
    public Map<String, Object> list(@RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        long uid = AuthUser.current().id();
        int l = Page.limit(size);
        return Map.of("items", svc.list(uid, l, Page.offset(page, l)), "unread", svc.unread(uid));
    }

    @PostMapping("/notifications/read")
    public ResponseEntity<Void> read(@RequestParam(required = false) Long id) {
        svc.markRead(AuthUser.current().id(), id);
        return ResponseEntity.noContent().build();
    }
}
