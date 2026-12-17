package kw.edu.drahmad.app;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * The public widget file ({@code /widget/feed.json}: titles only, the same for everybody), read the way
 * apple/ios/App/Shared/DrWidgetFeed.swift reads it. No Android types, so unit tests run it.
 */
final class DrFeed {
    /** The same pool iOS picks «مقال اليوم» from, so both phones show the same article. */
    static final int POOL = 60;

    static final class Item {
        final String title, category, date;
        final int seconds;

        Item(JSONObject from) {
            title = from.optString("t");
            category = from.optString("c");
            date = from.optString("dt");
            seconds = from.optInt("dur");
        }
    }

    /** Newest first. */
    final List<Item> articles = new ArrayList<>(), episodes = new ArrayList<>();

    /** Null for anything but a version 1 file with articles. */
    static DrFeed parse(String text) {
        if (text == null) return null;
        try {
            JSONObject json = new JSONObject(text);
            if (json.optInt("v") != 1) return null;
            DrFeed feed = new DrFeed();
            add(feed.articles, json.optJSONArray("articles"));
            add(feed.episodes, json.optJSONArray("episodes"));
            return feed.articles.isEmpty() ? null : feed;
        } catch (Exception error) {
            return null;
        }
    }

    private static void add(List<Item> into, JSONArray list) {
        for (int i = 0; list != null && i < list.length(); i++) {
            JSONObject from = list.optJSONObject(i);
            if (from != null && !from.optString("t").isEmpty()) into.add(new Item(from));
        }
    }

    /** Kuwait is UTC+3 all year. */
    private static final long KUWAIT_MS = 3L * 60 * 60 * 1000, DAY_MS = 24L * 60 * 60 * 1000;

    static long day(long now) {
        return Math.floorDiv(now + KUWAIT_MS, DAY_MS);
    }

    static long nextMidnight(long now) {
        return (day(now) + 1) * DAY_MS - KUWAIT_MS;
    }

    private static List<Item> from(List<Item> list, long day) {
        if (list.isEmpty()) return list;
        int start = (int) Math.floorMod(day, (long) list.size());
        List<Item> out = new ArrayList<>(list.subList(start, list.size()));
        out.addAll(list.subList(0, start));
        return out;
    }

    /** The day's article first, then the newest others. */
    List<Item> today(long now) {
        List<Item> pool = articles.subList(0, Math.min(POOL, articles.size()));
        Item first = from(pool, day(now)).get(0);
        List<Item> out = new ArrayList<>();
        out.add(first);
        for (Item item : pool) if (item != first) out.add(item);
        return out;
    }

    /** A different category each day (the fullest first, then by name), its articles starting at today's. */
    List<Item> category(long now) {
        Map<String, List<Item>> groups = new TreeMap<>();
        for (Item item : articles) {
            if (item.category.isEmpty()) continue;
            if (!groups.containsKey(item.category)) groups.put(item.category, new ArrayList<>());
            groups.get(item.category).add(item);
        }
        if (groups.isEmpty()) return new ArrayList<>();
        List<List<Item>> sorted = new ArrayList<>(groups.values());
        Collections.sort(sorted, (a, b) -> b.size() - a.size()); // Stable: equal sizes stay in name order.
        long day = day(now);
        return from(sorted.get((int) Math.floorMod(day, (long) sorted.size())), day);
    }

    static String clock(int seconds) {
        int s = Math.max(0, seconds);
        return s >= 3600 ? String.format(java.util.Locale.ROOT, "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String.format(java.util.Locale.ROOT, "%d:%02d", s / 60, s % 60);
    }
}
