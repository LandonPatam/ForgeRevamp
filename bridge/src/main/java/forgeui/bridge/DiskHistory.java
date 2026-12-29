package forgeui.bridge;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;

/** One manual disk and independently published, timestamped recovery points per group. */
final class DiskHistory {
    private DiskHistory() {}

    record Entry(Path file, SaveDiskStore disk, boolean automatic) {
        String id() { return (automatic ? "auto-" : "") + disk.saved(); }

        JsonObject summary() {
            var result = new JsonObject();
            result.addProperty("id", id());
            result.addProperty("turn", disk.turn());
            result.addProperty("saved", Long.toString(disk.saved()));
            result.addProperty("automatic", automatic);
            result.addProperty("player", disk.match().state().seats().get(activeSeat(disk.match().state().board())));
            return result;
        }
    }

    private static int activeSeat(String board) {
        return board.lines().filter(s -> s.startsWith("activeplayer=p")).findFirst()
                .map(s -> Integer.parseInt(s.substring("activeplayer=p".length()))).orElseThrow();
    }

    static Path automatic(Path manual, long saved) {
        return manual.resolveSibling(manual.getFileName() + ".auto-" + saved + ".json");
    }

    static List<Entry> list(Path manual) throws Exception {
        var result = new ArrayList<Entry>();
        if (manual == null || !Files.isDirectory(manual.getParent())) return result;
        add(result, manual, manual);
        try (var files = Files.newDirectoryStream(manual.getParent(), manual.getFileName() + ".auto-*.json")) {
            for (var file : files) add(result, manual, file);
        }
        result.sort(Comparator.comparingLong((Entry e) -> e.disk.saved()).reversed());
        return result;
    }

    private static void add(List<Entry> result, Path manual, Path file) {
        if (!Files.isRegularFile(file, java.nio.file.LinkOption.NOFOLLOW_LINKS)) return;
        try {
            var disk = SaveDiskStore.read(file);
            boolean auto = !manual.equals(file);
            if (auto && !automatic(manual, disk.saved()).equals(file)) return;
            if (!SaveDiskStore.file(manual.getParent(), disk.keys()).equals(manual)) return;
            var entry = new Entry(file, disk, auto);
            entry.summary(); // Skip an unreadable record without hiding earlier recovery points.
            result.add(entry);
        } catch (Exception invalid) {
            System.err.println("Skipping unreadable Save Disk");
        }
    }

    static JsonObject catalog(Path manual) throws Exception {
        var entries = list(manual);
        var result = entries.isEmpty() ? new JsonObject() : entries.get(0).summary();
        var options = new JsonArray();
        for (var entry : entries) options.add(entry.summary());
        result.add("choices", options);
        return result;
    }

    static void prune(Path manual, int keep) throws Exception {
        var old = list(manual).stream().filter(Entry::automatic).skip(keep).toList();
        for (var entry : old) Files.deleteIfExists(entry.file());
    }
}
