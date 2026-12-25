package com.edids.photo;

import com.edids.common.ApiException;
import com.edids.security.AuthUser;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.io.IOException;
import java.nio.file.*;
import java.time.Duration;
import java.time.Instant;
import java.util.HashSet;
import java.util.List;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Photos of deliveries and complaints, and the pictures of the products. The app makes them small before sending. Files are
 * kept on disk, never in MySQL. Photos of orders are deleted after a month; the order and its texts stay.
 */
@Service
public class PhotoService {
    private static final Logger log = LoggerFactory.getLogger(PhotoService.class);
    private static final int MAX_BYTES = 1024 * 1024;

    public enum Kind { DELIVERY, COMPLAINT }

    public record Photo(byte[] bytes, MediaType type) {}

    private final JdbcClient db;
    private final Path dir;
    private final int keepDays;

    public PhotoService(JdbcClient db, @Value("${edids.photos.dir}") Path dir, @Value("${edids.photos.keep-days}") int keepDays) {
        this.db = db; this.dir = dir; this.keepDays = keepDays;
    }

    /** Saves the photo of an order; a new one replaces the old one. The caller checks who may do this. */
    @Transactional
    public long save(long orderId, Kind kind, byte[] bytes, long userId) {
        String name = write(dir, bytes);
        remove(orderId, kind);
        db.sql("INSERT INTO photos (order_id, kind, file_name, uploaded_by) VALUES (?,?,?,?)").params(orderId, kind.name(), name, userId).update();
        return find(orderId, kind).orElseThrow();
    }

    /** The file itself has no row any more and goes with the next clean-up. */
    public void remove(long orderId, Kind kind) {
        db.sql("DELETE FROM photos WHERE order_id = ? AND kind = ?").params(orderId, kind.name()).update();
    }

    public Optional<Long> find(long orderId, Kind kind) {
        return db.sql("SELECT id FROM photos WHERE order_id = ? AND kind = ?").params(orderId, kind.name()).query(Long.class).optional();
    }

    /** The owner sees every photo, a shop and a customer only those of their own orders. */
    public Photo load(long id, AuthUser u) {
        record Row(String fileName, long customerId, long retailerId) {}
        Row r = db.sql("SELECT p.file_name, o.customer_id, o.retailer_id FROM photos p JOIN orders o ON o.id = p.order_id WHERE p.id = ?")
                .param(id).query(Row.class).optional().orElseThrow(() -> ApiException.notFound("Photo"));
        boolean allowed = switch (u.role()) {
            case "ADMIN", "OWNER" -> true;
            case "RETAILER" -> u.retailerId() != null && u.retailerId() == r.retailerId();
            case "CUSTOMER" -> u.id() == r.customerId();
            default -> false;
        };
        if (!allowed) throw ApiException.notFound("Photo");
        try {
            return read(dir.resolve(r.fileName()));
        } catch (NoSuchFileException e) {
            throw ApiException.notFound("Photo");
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    // ------------------------------------------------------------------ product pictures: public, kept until replaced
    private static final Pattern PICTURE = Pattern.compile("[0-9a-f-]{36}\\.(jpg|png|webp)");

    /** Saves the picture of a product and returns its file name. It has a folder of its own, which the clean-up leaves alone. */
    public String savePicture(byte[] bytes) { return write(dir.resolve("products"), bytes); }

    public Photo picture(String name) { return load("products", name); }

    // ------------------------------------------------------------------ proof of money given to the owner: kept with the entry
    public String saveCashPhoto(byte[] bytes) { return write(dir.resolve("cash"), bytes); }

    public Photo cashPhoto(String name) { return load("cash", name); }

    private Photo load(String folder, String name) {
        if (!PICTURE.matcher(name).matches()) throw ApiException.notFound("Photo");
        try {
            return read(dir.resolve(folder).resolve(name));
        } catch (NoSuchFileException e) {
            throw ApiException.notFound("Photo");
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    public void deletePicture(String name) {
        if (!PICTURE.matcher(name).matches()) return;
        try {
            Files.deleteIfExists(dir.resolve("products").resolve(name));
        } catch (IOException e) {
            log.warn("Picture {} was not deleted: {}", name, e.getMessage());
        }
    }

    private static String write(Path folder, byte[] bytes) {
        if (bytes == null || bytes.length == 0) throw ApiException.badRequest("Please take a photo");
        if (bytes.length > MAX_BYTES) throw ApiException.badRequest("The photo is too large");
        String name = UUID.randomUUID() + extension(bytes);
        try {
            Files.createDirectories(folder);
            Files.write(folder.resolve(name), bytes, StandardOpenOption.CREATE_NEW);
        } catch (IOException e) {
            throw new IllegalStateException("Photo could not be saved in " + folder, e);
        }
        return name;
    }

    private static Photo read(Path file) throws IOException {
        byte[] b = Files.readAllBytes(file);
        return new Photo(b, MediaType.parseMediaType("image/" + switch (extension(b)) {
            case ".png" -> "png";
            case ".webp" -> "webp";
            default -> "jpeg";
        }));
    }

    /** Every night: photos older than a month, unless a complaint still waits for them, and files without an order. */
    @Scheduled(cron = "0 45 3 * * *", zone = "${edids.business-zone:Asia/Kolkata}")
    public void cleanup() {
        int old = db.sql("""
                DELETE FROM photos WHERE created_at < NOW(3) - INTERVAL ? DAY
                AND order_id NOT IN (SELECT order_id FROM complaints WHERE status = 'OPEN')""").param(keepDays).update();
        if (!Files.isDirectory(dir)) return;
        // files first, names second: a photo saved in between is newer than the hour checked below
        int files = 0;
        List<Path> onDisk;
        try (var s = Files.list(dir)) { onDisk = s.filter(Files::isRegularFile).toList(); }
        catch (IOException e) { log.error("Cannot read the photo folder {}", dir, e); return; }
        Set<String> known = new HashSet<>(db.sql("SELECT file_name FROM photos").query(String.class).list());
        Instant hourAgo = Instant.now().minus(Duration.ofHours(1));
        for (Path f : onDisk) {
            try {
                if (known.contains(f.getFileName().toString()) || Files.getLastModifiedTime(f).toInstant().isAfter(hourAgo)) continue;
                Files.delete(f);
                files++;
            } catch (IOException e) {
                log.warn("Photo {} was not deleted: {}", f, e.getMessage());
            }
        }
        if (old + files > 0) log.info("Photo clean-up: {} expired, {} files deleted", old, files);
    }

    /** Recognises the picture by its first bytes, whatever the sender calls it. */
    private static String extension(byte[] b) {
        if (starts(b, 0, 0xFF, 0xD8, 0xFF)) return ".jpg";
        if (starts(b, 0, 0x89, 'P', 'N', 'G')) return ".png";
        if (starts(b, 0, 'R', 'I', 'F', 'F') && starts(b, 8, 'W', 'E', 'B', 'P')) return ".webp";
        throw ApiException.badRequest("This file is not a photo");
    }

    private static boolean starts(byte[] b, int at, int... magic) {
        if (b.length < at + magic.length) return false;
        for (int i = 0; i < magic.length; i++) if ((b[at + i] & 0xFF) != magic[i]) return false;
        return true;
    }
}
