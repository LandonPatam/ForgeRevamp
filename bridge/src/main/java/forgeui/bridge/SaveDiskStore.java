package forgeui.bridge;

import com.google.gson.Gson;
import com.google.gson.JsonObject;
import forge.game.player.RegisteredPlayer;
import forge.gui.GuiBase;
import forge.model.FModel;
import forge.player.LobbyPlayerHuman;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;

/** Host-only save. The only public metadata is the turn and date. */
record SaveDiskStore(int format, long saved, int turn, List<String> keys, LiveSaveDisk match) {
    static final int FORMAT = 1;
    static Path file(Path directory, List<String> keys) {
        if (keys.isEmpty() || keys.stream().anyMatch(k -> !k.matches("[a-f0-9]{64}"))
                || keys.stream().distinct().count() != keys.size())
            throw new IllegalArgumentException("Every friend needs a separate save-enabled client");
        try {
            String group = String.join("-", keys.stream().sorted().toList());
            byte[] hash = java.security.MessageDigest.getInstance("SHA-256")
                    .digest(group.getBytes(java.nio.charset.StandardCharsets.US_ASCII));
            return directory.resolve(java.util.HexFormat.of().formatHex(hash) + ".json");
        } catch (java.security.NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    static SaveDiskStore read(Path file) throws Exception {
        var entry = new Gson().fromJson(Files.readString(file), SaveDiskStore.class);
        if (entry.format != FORMAT || entry.match.state().version() != 1)
            throw new IllegalArgumentException("Incompatible Save Disk");
        return entry;
    }

    String profile(int seat) {
        return match.state().seats().get(match.order().indexOf(seat));
    }

    // A verifier failure must never replace the last playable checkpoint.
    void publish(Path file, String assets) throws Exception {
        Files.createDirectories(file.getParent());
        Path temp = Files.createTempFile(file.getParent(), "verify-", ".tmp");
        Process verifier = null;
        try {
            Files.writeString(temp, new Gson().toJson(this));
            String name = System.getProperty("os.name").startsWith("Windows") ? "java.exe" : "java";
            verifier = new ProcessBuilder(Path.of(System.getProperty("java.home"), "bin", name).toString(),
                    "-Xmx2g", "-cp", System.getProperty("java.class.path"), SaveDiskStore.class.getName(),
                    assets, temp.toString(), Long.toString(ProcessHandle.current().pid())).redirectOutput(ProcessBuilder.Redirect.DISCARD)
                    .redirectError(ProcessBuilder.Redirect.DISCARD).start();
            if (!verifier.waitFor(120, TimeUnit.SECONDS) || verifier.exitValue() != 0)
                throw new IllegalStateException("Fresh engine could not reproduce the checkpoint");
            Files.move(temp, file, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } finally {
            if (verifier != null && verifier.isAlive()) verifier.destroyForcibly().waitFor(5, TimeUnit.SECONDS);
            Files.deleteIfExists(temp);
        }
    }

    // No sockets, no live seat tokens, no automatic answers during reconstruction.
    public static void main(String[] args) {
        try {
            BridgeMain.watchParent(Long.parseLong(args[2]), 1000);
            GuiBase.setInterface(new HeadlessGuiBase(args[0]));
            FModel.initialize(null, null);
            var disk = read(Path.of(args[1]));
            var seats = new ArrayList<RegisteredPlayer>();
            var views = new ArrayList<BridgeGuiGame>();
            var decks = new ArrayList<forge.deck.Deck>();
            for (int i = 0; i < disk.match.decks().size(); i++) {
                var deck = disk.match.deck(i);
                decks.add(deck);
                var seat = RegisteredPlayer.forCommander(deck);
                seat.setPlayer(new LobbyPlayerHuman(disk.profile(i)));
                seats.add(seat);
                views.add(new BridgeGuiGame(new BridgeGuiGame.Listener() {
                    public void stateChanged() {}
                    public void send(JsonObject message) {}
                }));
            }
            var task = new java.util.concurrent.FutureTask<>(() ->
                    disk.match.restore(seats, LiveSaveDisk.manifest(decks), views));
            forge.util.ThreadUtil.invokeInGameThread(task);
            task.get(60, TimeUnit.SECONDS);
            System.exit(0);
        } catch (Throwable failure) {
            System.exit(1);
        }
    }
}
