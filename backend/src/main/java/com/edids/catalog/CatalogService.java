package com.edids.catalog;

import com.edids.common.ApiException;
import com.edids.common.Audit;
import com.edids.photo.PhotoService;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDateTime;
import java.util.*;

@Service
public class CatalogService {
    private final JdbcClient db;
    private final Audit audit;
    private final PhotoService photos;

    public CatalogService(JdbcClient db, Audit audit, PhotoService photos) { this.db = db; this.audit = audit; this.photos = photos; }

    /** The main size (saleUnit, unitSize, currentPrice) is one of the sizes; shops ask the farm for eggs in it. */
    public record Product(long id, String name, String nameHi, String description, String saleUnit, int unitSize,
                          BigDecimal currentPrice, String imageUrl, int lowStockThreshold, int nearExpiryDays, String status,
                          BaseUnit baseUnit, List<ProductSize> sizes) {}

    /** One way a variety is sold, for example a tray of 30 eggs, with its own price. */
    public record ProductSize(String saleUnit, int unitSize, BigDecimal price) {}

    public record SizeReq(@NotBlank @Pattern(regexp = UNITS) String saleUnit,
                          @NotNull @DecimalMin("0.01") @DecimalMax("99999.99") @Digits(integer = 5, fraction = 2) BigDecimal price) {}

    /** {@code sizes} are all sizes on sale. Older apps send one {@code saleUnit} and {@code price} instead. */
    public record ProductReq(@NotBlank @Size(min = 2, max = 60) String name,
                             @Size(max = 60) String nameHi,
                             @Size(max = 500) String description,
                             @Pattern(regexp = UNITS) String saleUnit,
                             @DecimalMin("0.01") @DecimalMax("99999.99") @Digits(integer = 5, fraction = 2) BigDecimal price,
                             @Size(max = 6) List<@Valid @NotNull SizeReq> sizes,
                             @PositiveOrZero Integer lowStockThreshold,
                             @Min(0) @Max(60) Integer nearExpiryDays,
                             @Pattern(regexp = "ACTIVE|INACTIVE") String status) {}

    public record PriceReq(@NotNull @DecimalMin("0.01") @DecimalMax("99999.99") @Digits(integer = 5, fraction = 2) BigDecimal price) {}

    public static final String UNITS = "PIECE|PACK_6|PACK_12|TRAY_30|PCS_1|PCS_6|PCS_12|G_100|G_250|G_500|KG_1|KG_2|KG_5|ML_250|ML_500|L_1|L_2|L_5";
    /** SQL for " (tray of 30)" or " (5 kg)" after the name of an item; nothing for a single egg. */
    public static String sizeSql(String column) {
        return """
                CASE %1$s WHEN 'PIECE' THEN '' WHEN 'PACK_6' THEN ' (pack of 6)' WHEN 'PACK_12' THEN ' (pack of 12)' WHEN 'TRAY_30' THEN ' (tray of 30)'
                ELSE CONCAT(' (', SUBSTRING_INDEX(%1$s, '_', -1), CASE SUBSTRING_INDEX(%1$s, '_', 1) WHEN 'PCS' THEN ' pc' WHEN 'G' THEN ' g'
                    WHEN 'KG' THEN ' kg' WHEN 'ML' THEN ' ml' ELSE ' litre' END, ')') END""".formatted(column);
    }

    static final String COLS = "id, name, name_hi, description, sale_unit, unit_size, current_price, image_url, low_stock_threshold, near_expiry_days, status, base_unit";

    public List<Product> list(boolean activeOnly) {
        Map<Long, List<ProductSize>> sizes = sizes(null);
        return db.sql("SELECT " + COLS + " FROM products " + (activeOnly ? "WHERE status = 'ACTIVE' " : "") + "ORDER BY name")
                .query((rs, i) -> product(rs, sizes)).list();
    }

    public Product get(long id) {
        Map<Long, List<ProductSize>> sizes = sizes(id);
        return db.sql("SELECT " + COLS + " FROM products WHERE id = ?").param(id).query((rs, i) -> product(rs, sizes)).optional()
                .orElseThrow(() -> ApiException.notFound("Product"));
    }

    private static Product product(ResultSet rs, Map<Long, List<ProductSize>> sizes) throws SQLException {
        long id = rs.getLong("id");
        return new Product(id, rs.getString("name"), rs.getString("name_hi"), rs.getString("description"), rs.getString("sale_unit"),
                rs.getInt("unit_size"), rs.getBigDecimal("current_price"), rs.getString("image_url"), rs.getInt("low_stock_threshold"),
                rs.getInt("near_expiry_days"), rs.getString("status"), BaseUnit.valueOf(rs.getString("base_unit")), sizes.getOrDefault(id, List.of()));
    }

    /** Sizes on sale by product, smallest first; of one product or, with null, of all. */
    public Map<Long, List<ProductSize>> sizes(Long productId) {
        Map<Long, List<ProductSize>> m = new HashMap<>();
        db.sql("SELECT product_id, sale_unit, unit_size, price FROM product_sizes WHERE :p IS NULL OR product_id = :p ORDER BY unit_size")
                .param("p", productId)
                .query(rs -> { m.computeIfAbsent(rs.getLong(1), k -> new ArrayList<>())
                        .add(new ProductSize(rs.getString(2), rs.getInt(3), rs.getBigDecimal(4))); });
        return m;
    }

    @Transactional
    public Product create(ProductReq r, long userId) {
        Map<String, BigDecimal> prices = prices(r, null);
        String main = mainUnit(prices, null);
        var kh = new GeneratedKeyHolder();
        db.sql("""
                INSERT INTO products (name, name_hi, description, sale_unit, unit_size, current_price,
                                      low_stock_threshold, near_expiry_days, status, base_unit)
                VALUES (?,?,?,?,?,?,?,?,?,?)""")
                .params(r.name().trim(), r.nameHi(), r.description(), main, BaseUnit.size(main), prices.get(main),
                        r.lowStockThreshold() == null ? BaseUnit.of(main).lowStock() : r.lowStockThreshold(),
                        r.nearExpiryDays() == null ? 3 : r.nearExpiryDays(), r.status() == null ? "ACTIVE" : r.status(), BaseUnit.of(main).name())
                .update(kh);
        long id = kh.getKey().longValue();
        savePrices(id, List.of(), prices, userId);
        audit.log(userId, "PRODUCT_CREATE", "product", id, null, r);
        return get(id);
    }

    @Transactional
    public Product update(long id, ProductReq r, long userId) {
        db.sql("SELECT id FROM products WHERE id = ? FOR UPDATE").param(id).query(Long.class).optional();
        Product old = get(id);
        Map<String, BigDecimal> prices = prices(r, old);
        String main = mainUnit(prices, r.sizes() == null ? r.saleUnit() : old.saleUnit());
        db.sql("""
                UPDATE products SET name=?, name_hi=?, description=?, sale_unit=?, unit_size=?, current_price=?,
                       low_stock_threshold=?, near_expiry_days=?, status=? WHERE id=?""")
                .params(r.name().trim(), r.nameHi(), r.description(), main, BaseUnit.size(main), prices.get(main),
                        r.lowStockThreshold() == null ? old.lowStockThreshold() : r.lowStockThreshold(),
                        r.nearExpiryDays() == null ? old.nearExpiryDays() : r.nearExpiryDays(),
                        r.status() == null ? old.status() : r.status(), id)
                .update();
        savePrices(id, old.sizes(), prices, userId);
        audit.log(userId, "PRODUCT_UPDATE", "product", id, old, r);
        return get(id);
    }

    private static final String PICTURES = "/public/pictures/";

    /** New picture of a product, or none with null. Its address changes with every picture, so phones may keep it for long. */
    public Product setPicture(long id, byte[] bytes, long userId) {
        Product old = get(id);
        String url = bytes == null ? null : PICTURES + photos.savePicture(bytes);
        db.sql("UPDATE products SET image_url = ? WHERE id = ?").params(url, id).update();
        audit.log(userId, "PICTURE_CHANGE", "product", id, old.imageUrl(), url);
        if (old.imageUrl() != null && old.imageUrl().startsWith(PICTURES)) photos.deletePicture(old.imageUrl().substring(PICTURES.length()));
        return get(id);
    }

    /** New price of the main size; the other sizes keep theirs. */
    @Transactional
    public Product setPrice(long id, BigDecimal price, long userId) {
        db.sql("SELECT id FROM products WHERE id = ? FOR UPDATE").param(id).query(Long.class).optional();
        Product old = get(id);
        Map<String, BigDecimal> prices = byUnit(old.sizes());
        prices.put(old.saleUnit(), price);
        db.sql("UPDATE products SET current_price = ? WHERE id = ?").params(price, id).update();
        savePrices(id, old.sizes(), prices, userId);
        return get(id);
    }

    public List<Map<String, Object>> priceHistory(long id) {
        return db.sql("""
                SELECT price, sale_unit AS saleUnit, effective_from AS effectiveFrom FROM product_prices
                WHERE product_id = ? ORDER BY effective_from DESC, id DESC""").param(id).query().listOfRows();
    }

    /** Price of every size that will be on sale after this request. */
    private static Map<String, BigDecimal> prices(ProductReq r, Product old) {
        Map<String, BigDecimal> m = allPrices(r, old);
        if (m.keySet().stream().map(BaseUnit::of).distinct().count() > 1) throw ApiException.badRequest("Use only one kind of size for an item");
        if (old != null && BaseUnit.of(m.keySet().iterator().next()) != old.baseUnit())
            throw ApiException.badRequest("How this item is measured cannot be changed. Add a new item instead.");
        return m;
    }

    private static Map<String, BigDecimal> allPrices(ProductReq r, Product old) {
        Map<String, BigDecimal> m = new LinkedHashMap<>();
        if (r.sizes() != null) {
            if (r.sizes().isEmpty()) throw ApiException.badRequest("Choose at least one size");
            for (SizeReq s : r.sizes()) {
                if (m.put(s.saleUnit(), s.price()) != null) throw ApiException.badRequest("Each size can be added only once");
            }
            return m;
        }
        if (r.saleUnit() == null || r.price() == null) throw ApiException.badRequest("Size and price are required");
        if (old != null) { // an older app changes only the main size
            m.putAll(byUnit(old.sizes()));
            m.remove(old.saleUnit());
        }
        m.put(r.saleUnit(), r.price());
        return m;
    }

    /** The wanted main size while it is on sale, else the largest one. */
    private static String mainUnit(Map<String, BigDecimal> prices, String wanted) {
        return prices.containsKey(wanted) ? wanted : Collections.max(prices.keySet(), Comparator.comparing(BaseUnit::size));
    }

    private static Map<String, BigDecimal> byUnit(List<ProductSize> sizes) {
        Map<String, BigDecimal> m = new LinkedHashMap<>();
        for (ProductSize s : sizes) m.put(s.saleUnit(), s.price());
        return m;
    }

    /** New prices apply to orders confirmed from now on; confirmed orders keep their price (BR-15). */
    private void savePrices(long id, List<ProductSize> oldSizes, Map<String, BigDecimal> prices, long userId) {
        Map<String, BigDecimal> old = byUnit(oldSizes);
        for (String unit : old.keySet()) {
            if (!prices.containsKey(unit)) db.sql("DELETE FROM product_sizes WHERE product_id = ? AND sale_unit = ?").params(id, unit).update();
        }
        LocalDateTime now = LocalDateTime.now();
        prices.forEach((unit, price) -> {
            BigDecimal before = old.get(unit);
            if (before != null && before.compareTo(price) == 0) return;
            db.sql("""
                    INSERT INTO product_sizes (product_id, sale_unit, unit_size, price) VALUES (?,?,?,?)
                    ON DUPLICATE KEY UPDATE price = VALUES(price)""").params(id, unit, BaseUnit.size(unit), price).update();
            db.sql("INSERT INTO product_prices (product_id, sale_unit, price, effective_from, created_by) VALUES (?,?,?,?,?)")
                    .params(id, unit, price, now, userId).update();
            if (before != null)
                audit.log(userId, "PRICE_CHANGE", "product", id, Map.of("saleUnit", unit, "price", before), Map.of("saleUnit", unit, "price", price));
        });
    }
}
