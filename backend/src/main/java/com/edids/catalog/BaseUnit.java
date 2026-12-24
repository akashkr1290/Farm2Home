package com.edids.catalog;

import java.math.BigDecimal;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;

/** In what the stock of an item is counted, and the sizes in which it can be sold. */
public enum BaseUnit {
    EGG("PIECE", 1, "PACK_6", 6, "PACK_12", 12, "TRAY_30", 30),
    PIECE("PCS_1", 1, "PCS_6", 6, "PCS_12", 12),
    GRAM("G_100", 100, "G_250", 250, "G_500", 500, "KG_1", 1000, "KG_2", 2000, "KG_5", 5000),
    ML("ML_250", 250, "ML_500", 500, "L_1", 1000, "L_2", 2000, "L_5", 5000);

    private final Map<String, Integer> sizes = new LinkedHashMap<>();

    BaseUnit(Object... sizes) {
        for (int i = 0; i < sizes.length; i += 2) this.sizes.put((String) sizes[i], (Integer) sizes[i + 1]);
    }

    /** Null for an unknown size. */
    static BaseUnit of(String saleUnit) {
        return Arrays.stream(values()).filter(b -> b.sizes.containsKey(saleUnit)).findFirst().orElse(null);
    }

    static int size(String saleUnit) { return of(saleUnit).sizes.get(saleUnit); }

    /** Default warning level: 60 eggs, 10 pieces, 5 kg or 5 litres. */
    int lowStock() { return switch (this) { case EGG -> 60; case PIECE -> 10; default -> 5000; }; }

    /** "30 eggs", "1.5 kg", "750 ml". */
    public String text(int n) {
        return switch (this) {
            case EGG -> n + (n == 1 ? " egg" : " eggs");
            case PIECE -> n + (n == 1 ? " piece" : " pieces");
            case GRAM -> n > 0 && n < 1000 ? n + " g" : thousands(n) + " kg";
            case ML -> n > 0 && n < 1000 ? n + " ml" : thousands(n) + " litre";
        };
    }

    private static String thousands(int n) { return BigDecimal.valueOf(n, 3).stripTrailingZeros().toPlainString(); }

}
