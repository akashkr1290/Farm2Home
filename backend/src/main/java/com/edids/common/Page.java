package com.edids.common;

import java.util.List;

public record Page<T>(List<T> items, int page, int size, long total) {
    public static int limit(Integer size) { return size == null ? 20 : Math.max(1, Math.min(size, 100)); }
    public static int offset(Integer page, int size) { return (page == null ? 0 : Math.max(0, page)) * size; }
}
