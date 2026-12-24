package com.edids.photo;

import com.edids.security.AuthUser;
import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.Duration;

@RestController
@RequestMapping("/api/v1/photos")
public class PhotoController {
    private final PhotoService photos;
    public PhotoController(PhotoService photos) { this.photos = photos; }

    @GetMapping("/{id}")
    public ResponseEntity<byte[]> get(@PathVariable long id) {
        PhotoService.Photo p = photos.load(id, AuthUser.current());
        return ResponseEntity.ok().contentType(p.type()).cacheControl(CacheControl.maxAge(Duration.ofHours(1)).cachePrivate()).body(p.bytes());
    }
}
