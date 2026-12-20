package com.edids.catalog;

import com.edids.common.ApiException;
import com.edids.common.Audit;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

@Service
public class CatalogService {
    private final JdbcClient db;
    private final Audit audit;

    public CatalogService(JdbcClient db, Audit audit) { this.db = db; this.audit = audit; }

    public record Product(long id, String name, String nameHi, String description, String saleUnit, int unitSize,
                          BigDecimal currentPrice, String imageUrl, int lowStockThreshold, int nearExpiryDays, String status) {}

    public record ProductReq(@NotBlank @Size(min = 2, max = 60) String name,
                             @Size(max = 60) String nameHi,
                             @Size(max = 500) String description,
                             @NotBlank @Pattern(regexp = "PIECE|PACK_6|PACK_12|TRAY_30") String saleUnit,
                             @NotNull @DecimalMin("0.01") @DecimalMax("99999.99") @Digits(integer = 5, fraction = 2) BigDecimal price,
                             @Size(max = 300) String imageUrl,
                             @PositiveOrZero Integer lowStockThreshold,
                             @Min(0) @Max(60) Integer nearExpiryDays,
                             @Pattern(regexp = "ACTIVE|INACTIVE") String status) {}

    public record PriceReq(@NotNull @DecimalMin("0.01") @DecimalMax("99999.99") @Digits(integer = 5, fraction = 2) BigDecimal price) {}

    static final Map<String, Integer> UNIT_SIZE = Map.of("PIECE", 1, "PACK_6", 6, "PACK_12", 12, "TRAY_30", 30);
    static final String COLS = "id, name, name_hi, description, sale_unit, unit_size, current_price, image_url, low_stock_threshold, near_expiry_days, status";

    public List<Product> list(boolean activeOnly) {
        return db.sql("SELECT " + COLS + " FROM products " + (activeOnly ? "WHERE status = 'ACTIVE' " : "") + "ORDER BY name")
                .query(Product.class).list();
    }

    public Product get(long id) {
        return db.sql("SELECT " + COLS + " FROM products WHERE id = ?").param(id).query(Product.class).optional()
                .orElseThrow(() -> ApiException.notFound("Product"));
    }

    @Transactional
    public Product create(ProductReq r, long userId) {
        var kh = new GeneratedKeyHolder();
        db.sql("""
                INSERT INTO products (name, name_hi, description, sale_unit, unit_size, current_price, image_url,
                                      low_stock_threshold, near_expiry_days, status)
                VALUES (?,?,?,?,?,?,?,?,?,?)""")
                .params(r.name().trim(), r.nameHi(), r.description(), r.saleUnit(), UNIT_SIZE.get(r.saleUnit()), r.price(),
                        r.imageUrl(), r.lowStockThreshold() == null ? 60 : r.lowStockThreshold(),
                        r.nearExpiryDays() == null ? 3 : r.nearExpiryDays(), r.status() == null ? "ACTIVE" : r.status())
                .update(kh);
        long id = kh.getKey().longValue();
        db.sql("INSERT INTO product_prices (product_id, price, effective_from, created_by) VALUES (?,?,?,?)")
                .params(id, r.price(), LocalDateTime.now(), userId).update();
        audit.log(userId, "PRODUCT_CREATE", "product", id, null, r);
        return get(id);
    }

    @Transactional
    public Product update(long id, ProductReq r, long userId) {
        Product old = get(id);
        db.sql("""
                UPDATE products SET name=?, name_hi=?, description=?, sale_unit=?, unit_size=?, image_url=?,
                       low_stock_threshold=?, near_expiry_days=?, status=? WHERE id=?""")
                .params(r.name().trim(), r.nameHi(), r.description(), r.saleUnit(), UNIT_SIZE.get(r.saleUnit()), r.imageUrl(),
                        r.lowStockThreshold() == null ? old.lowStockThreshold() : r.lowStockThreshold(),
                        r.nearExpiryDays() == null ? old.nearExpiryDays() : r.nearExpiryDays(),
                        r.status() == null ? old.status() : r.status(), id)
                .update();
        if (r.price().compareTo(old.currentPrice()) != 0) setPrice(id, r.price(), userId);
        audit.log(userId, "PRODUCT_UPDATE", "product", id, old, r);
        return get(id);
    }

    /** New price applies to orders confirmed from now on; confirmed orders keep their price (BR-15). */
    @Transactional
    public Product setPrice(long id, BigDecimal price, long userId) {
        Product old = get(id);
        db.sql("UPDATE products SET current_price = ? WHERE id = ?").params(price, id).update();
        db.sql("INSERT INTO product_prices (product_id, price, effective_from, created_by) VALUES (?,?,?,?)")
                .params(id, price, LocalDateTime.now(), userId).update();
        audit.log(userId, "PRICE_CHANGE", "product", id, Map.of("price", old.currentPrice()), Map.of("price", price));
        return get(id);
    }

    public List<Map<String, Object>> priceHistory(long id) {
        return db.sql("SELECT price, effective_from AS effectiveFrom FROM product_prices WHERE product_id = ? ORDER BY effective_from DESC")
                .param(id).query().listOfRows();
    }
}
