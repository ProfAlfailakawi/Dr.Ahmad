package kw.edu.drahmad.app;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import org.junit.Test;

public class DrFeedTest {
    private static final String FEED = "{\"v\":1,\"articles\":[{\"t\":\"a\",\"c\":\"x\"},{\"t\":\"b\",\"c\":\"y\"},{\"t\":\"c\",\"c\":\"y\"}],\"episodes\":[{\"t\":\"e\",\"dur\":219}]}";

    @Test public void theDaysArticleTurnsAtKuwaitMidnight() {
        DrFeed feed = DrFeed.parse(FEED);
        long midnight = DrFeed.nextMidnight(0);
        assertEquals(21 * 60 * 60 * 1000L, midnight);
        assertEquals("a", feed.today(midnight - 1).get(0).title);
        assertEquals("b", feed.today(midnight).get(0).title);
        assertEquals(3, feed.today(midnight).size());
    }

    @Test public void theFullestCategoryComesFirst() {
        DrFeed feed = DrFeed.parse(FEED);
        assertEquals("y", feed.category(0).get(0).category);
        assertEquals("x", feed.category(DrFeed.nextMidnight(0)).get(0).category);
    }

    @Test public void onlyAReadableFileIsKept() {
        assertNull(DrFeed.parse("<html>"));
        assertNull(DrFeed.parse("{\"v\":2}"));
        assertNull(DrFeed.parse("{\"v\":1,\"articles\":[]}"));
        assertEquals("3:39", DrFeed.clock(219));
    }
}
