package forgeui.bridge;

import java.nio.file.Path;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;

/** A single verifier, with at most one newer automatic position waiting behind it. */
final class DiskWriter {
    private final java.util.concurrent.ExecutorService worker = Executors.newSingleThreadExecutor(r -> {
        var t = new Thread(r, "save-disk");
        t.setDaemon(true);
        return t;
    });
    private final AtomicReference<SaveDiskStore> next = new AtomicReference<>();
    private final Path manual;
    interface Publisher { void publish(SaveDiskStore disk, Path file) throws Exception; }
    private final Publisher publisher;
    private final Runnable refresh;
    private final int keep;
    private final int interval;
    private int nextTurn = 1;
    private volatile int failedTurn = -1;
    volatile int verifiedTurn;
    volatile boolean failed;

    DiskWriter(Path manual, int keep, int interval, Publisher publisher, Runnable refresh) {
        this.manual = manual;
        this.publisher = publisher;
        this.refresh = refresh;
        this.keep = keep;
        this.interval = interval;
    }

    boolean due(int turn) {
        return interval > 0 && turn > 0 && (turn >= nextTurn ||
                (failedTurn == nextTurn - interval && turn >= failedTurn));
    }

    void resumed(int turn) { nextTurn = turn + interval; }

    void manual(SaveDiskStore save, Consumer<Boolean> done) {
        worker.execute(() -> {
            boolean ok = false;
            try { publisher.publish(save, manual); ok = true; }
            catch (Exception error) { System.err.println("Manual disk verification failed"); }
            done.accept(ok);
        });
    }

    void automatic(SaveDiskStore save) {
        failedTurn = -1;
        nextTurn = save.turn() + interval;
        if (next.getAndSet(save) != null) return;
        worker.execute(() -> {
            var current = next.getAndSet(null);
            try {
                publisher.publish(current, DiskHistory.automatic(manual, current.saved()));
                verifiedTurn = current.turn();
                failed = false;
            } catch (Exception error) {
                failedTurn = current.turn();
                failed = true;
                return;
            } finally {
                refresh.run();
            }
            try { DiskHistory.prune(manual, keep); }
            catch (Exception error) { System.err.println("Autosave history cleanup deferred"); }
        });
    }

    void close() {
        worker.shutdownNow();
        try { worker.awaitTermination(2, java.util.concurrent.TimeUnit.SECONDS); }
        catch (InterruptedException e) { Thread.currentThread().interrupt(); }
    }
}
