package com.edids.geo;

import org.springframework.core.io.ClassPathResource;
import org.springframework.stereotype.Service;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Comparator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * The villages of Nawada and Jehanabad, kept in memory from geo/villages.csv, so they can be searched
 * on every letter without any outside service. Hindi and other spellings of a name are found too.
 */
@Service
public class VillageList {
    private static final int LIMIT = 15;
    private static final int NO_MATCH = Integer.MAX_VALUE;
    /** From here on a match only has a similar spelling. */
    private static final int SIMILAR = 10;
    /** Words people add after a village name. */
    private static final Set<String> EXTRA = Set.of("bihar", "india", "gaon", "gav", "gram", "village", "bazar", "bajar", "block", "jila",
            "बिहार", "भारत", "गांव", "गाँव", "ग्राम", "बाजार", "बाज़ार", "जिला", "ज़िला", "प्रखंड");

    public record Village(String name, String block, String district, double latitude, double longitude, String near,
                          String pincode) {
        /** Only the PIN code area is known: the point can be some kilometres off. */
        public boolean rough() { return !pincode.isEmpty(); }

        public String area() {
            if (rough()) return "PIN " + pincode + ", " + district;
            return (near.isEmpty() ? "" : "near " + near + ", ") + block + " block, " + district;
        }
    }

    private record Entry(Village village, boolean town, String key, String bones, List<String> words, List<String> around) {}

    private record Hit(Entry entry, int score) {}

    private final List<Entry> entries;

    public VillageList() {
        try (var in = new BufferedReader(new InputStreamReader(new ClassPathResource("geo/villages.csv").getInputStream(), StandardCharsets.UTF_8))) {
            entries = in.lines().filter(l -> !l.startsWith("#")).map(VillageList::entry).toList();
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    private static Entry entry(String line) {
        String[] c = line.split(",", -1);
        var v = new Village(c[0], c[1], c[2], Double.parseDouble(c[3]), Double.parseDouble(c[4]), c[5], c[6].length() == 6 ? c[6] : "");
        String key = key(v.name());
        return new Entry(v, "1".equals(c[6]), key, bones(key), wordBones(v.name()),
                wordBones(v.near() + " " + v.block() + " " + v.district()));
    }

    /** Best matches first. After the village the text may name its block or district: "Rampur Hisua". */
    public List<Village> find(String text) {
        if (text.strip().length() < 2) return List.of();
        List<String> words = Arrays.stream(text.toLowerCase(Locale.ROOT).split("[\\s,.()-]+"))
                .filter(w -> !w.isEmpty() && !w.chars().allMatch(Character::isDigit)).toList();
        List<Reading> readings = readings(words);
        List<Hit> hits = new ArrayList<>();
        for (Entry e : entries) {
            int s = score(e, readings);
            if (s != NO_MATCH) hits.add(new Hit(e, s));
        }
        boolean good = hits.stream().anyMatch(h -> h.score() < SIMILAR);
        return hits.stream().filter(h -> !good || h.score() < SIMILAR)
                .sorted(Comparator.comparingInt(Hit::score)
                        .thenComparing(h -> !h.entry().town())
                        .thenComparing(h -> h.entry().village().rough())
                        .thenComparing(h -> h.entry().village().name().length())
                        .thenComparing(h -> h.entry().village().name())
                        .thenComparing(h -> h.entry().village().block()))
                .limit(LIMIT).map(h -> h.entry().village()).toList();
    }

    /** Whether the list holds this very name, so that no other search is needed. */
    public boolean knows(String text) {
        List<Village> found = find(text);
        return !found.isEmpty() && !found.getFirst().rough() && key(found.getFirst().name()).equals(key(text));
    }

    /** The first words of the text as a village name, the others as its surroundings. */
    private record Reading(String name, String nameBones, List<String> around) {}

    private static List<Reading> readings(List<String> words) {
        List<Reading> out = new ArrayList<>();
        for (int n = words.size(); n > 0; n--) {
            String name = key(String.join("", words.subList(0, n)));
            if (name.length() < 2) continue;
            out.add(new Reading(name, bones(name), words.subList(n, words.size()).stream()
                    .filter(w -> !EXTRA.contains(w)).map(w -> bones(key(w))).toList()));
        }
        return out;
    }

    private static int score(Entry e, List<Reading> readings) {
        int best = NO_MATCH;
        for (Reading r : readings) {
            if (r.around().stream().allMatch(w -> e.around().stream().anyMatch(a -> w.length() > 1 ? a.startsWith(w) : a.equals(w)))) {
                best = Math.min(best, nameScore(e, r.name(), r.nameBones()));
            }
        }
        return best;
    }

    private static int nameScore(Entry e, String q, String b) {
        if (e.key().equals(q)) return 0;
        if (e.key().startsWith(q)) return 1;
        if (b.length() > 1 && e.bones().equals(b)) return 2;
        if (b.length() > 1 && e.bones().startsWith(b)) return 3;
        if (b.length() > 1 && e.words().stream().anyMatch(w -> w.startsWith(b))) return 4;
        if (q.length() > 3 && e.key().contains(q)) return 5;
        int allowed = q.length() < 5 ? 0 : q.length() < 8 ? 1 : 2;
        if (allowed == 0) return NO_MATCH;
        int d = Math.min(distance(e.key(), q), distance(e.key().substring(0, Math.min(q.length(), e.key().length())), q) + 1);
        return d <= allowed ? SIMILAR + d : NO_MATCH;
    }

    private static int distance(String a, String b) {
        int[] row = new int[b.length() + 1];
        for (int j = 0; j <= b.length(); j++) row[j] = j;
        for (int i = 1; i <= a.length(); i++) {
            int corner = row[0];
            row[0] = i;
            for (int j = 1; j <= b.length(); j++) {
                int up = row[j];
                row[j] = Math.min(Math.min(row[j], row[j - 1]) + 1, corner + (a.charAt(i - 1) == b.charAt(j - 1) ? 0 : 1));
                corner = up;
            }
        }
        return row[b.length()];
    }

    // ---- one spelling for the many ways to write a name ----

    private static final Map<Character, String> CONSONANTS = Map.ofEntries(
            Map.entry('क', "k"), Map.entry('ख', "k"), Map.entry('ग', "g"), Map.entry('घ', "g"), Map.entry('ङ', "n"),
            Map.entry('च', "c"), Map.entry('छ', "c"), Map.entry('ज', "j"), Map.entry('झ', "j"), Map.entry('ञ', "n"),
            Map.entry('ट', "t"), Map.entry('ठ', "t"), Map.entry('ड', "d"), Map.entry('ढ', "d"), Map.entry('ण', "n"),
            Map.entry('त', "t"), Map.entry('थ', "t"), Map.entry('द', "d"), Map.entry('ध', "d"), Map.entry('न', "n"),
            Map.entry('प', "p"), Map.entry('फ', "p"), Map.entry('ब', "b"), Map.entry('भ', "b"), Map.entry('म', "m"),
            Map.entry('य', "y"), Map.entry('र', "r"), Map.entry('ल', "l"), Map.entry('व', "v"), Map.entry('श', "s"),
            Map.entry('ष', "s"), Map.entry('स', "s"), Map.entry('ह', "h"));
    private static final Map<Character, String> VOWELS = Map.ofEntries(
            Map.entry('अ', "a"), Map.entry('आ', "a"), Map.entry('इ', "i"), Map.entry('ई', "i"), Map.entry('उ', "u"), Map.entry('ऊ', "u"),
            Map.entry('ऋ', "ri"), Map.entry('ए', "e"), Map.entry('ऐ', "ai"), Map.entry('ओ', "o"), Map.entry('औ', "au"));
    private static final Map<Character, String> SIGNS = Map.ofEntries(
            Map.entry('ा', "a"), Map.entry('ि', "i"), Map.entry('ी', "i"), Map.entry('ु', "u"), Map.entry('ू', "u"), Map.entry('ृ', "ri"),
            Map.entry('े', "e"), Map.entry('ै', "ai"), Map.entry('ो', "o"), Map.entry('ौ', "au"), Map.entry('्', ""));

    /** The sound of a name: "Kauakol", "Kawakol" and "Kavakol" become the same. */
    static String key(String name) {
        return latin(name.toLowerCase(Locale.ROOT)).replaceAll("[^a-z]", "")
                .replace("ee", "i").replace("oo", "u").replace("ph", "p").replace('f', 'p').replace('w', 'b').replace('v', 'b').replace('z', 'j')
                .replace('q', 'k').replace("x", "ks").replaceAll("ch+", "c").replaceAll("(?<=[kgjtdbs])h", "")
                .replaceAll("au(?=[aeiou])", "ab").replace("iy", "i").replaceAll("m(?=[bp])", "n")
                .replaceAll("(.)\\1+", "$1").replaceAll("(?<=..)ah?$", "");
    }

    /** The key without "a" (except in front), which is written or left out freely, and not at all in Hindi. */
    private static String bones(String key) {
        return key.replaceAll("(?<=.)a", "").replaceAll("m(?=[bp])", "n").replaceAll("(.)\\1+", "$1");
    }

    private static List<String> wordBones(String text) {
        return Arrays.stream(text.split(" ")).map(w -> bones(key(w))).filter(w -> !w.isEmpty()).toList();
    }

    private static String latin(String s) {
        var out = new StringBuilder();
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            String consonant = CONSONANTS.get(c);
            if (consonant != null) {
                out.append(consonant);
                int next = i + 1 < s.length() && s.charAt(i + 1) == '़' ? i + 2 : i + 1; // skip the dot below
                if (next >= s.length() || !SIGNS.containsKey(s.charAt(next))) out.append('a');
            } else if (c == 'ं' || c == 'ँ') {
                out.append('n');
            } else {
                out.append(VOWELS.getOrDefault(c, SIGNS.getOrDefault(c, String.valueOf(c))));
            }
        }
        return out.toString();
    }
}
