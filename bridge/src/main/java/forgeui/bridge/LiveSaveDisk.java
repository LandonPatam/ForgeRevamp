package forgeui.bridge;

import com.google.gson.Gson;
import forge.deck.Deck;
import forge.game.Game;
import forge.game.GameStage;
import forge.game.GameType;
import forge.game.Match;
import forge.game.player.RegisteredPlayer;
import forge.gui.control.FControlGameEventHandler;
import forge.player.PlayerControllerHuman;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.EnumSet;
import java.util.List;

/** Local integration experiment. No connection credentials or client-supplied paths. */
record LiveSaveDisk(SaveDisk state, List<Integer> order, int first, List<String> decks, List<Integer> turns) {
    static List<String> manifest(List<Deck> decks) {
        return decks.stream().map(d -> {
            var text = new StringBuilder("[metadata]\nName=Saved deck\n");
            for (var section : d) {
                if (section.getValue().isEmpty()) continue;
                text.append('[').append(section.getKey().name()).append("]\n")
                        .append(section.getValue().toCardList("\n")).append('\n');
            }
            return text.toString();
        }).toList();
    }

    Deck deck(int seat) {
        return forge.deck.io.DeckSerializer.fromSections(
                forge.util.FileSection.parseSections(decks.get(seat).lines().toList()));
    }

    static LiveSaveDisk capture(Game game, List<RegisteredPlayer> seats, List<String> decks) {
        var order = game.getPlayers().stream().map(p -> seats.indexOf(p.getRegisteredPlayer())).toList();
        int first = game.getPlayers().indexOf(game.getStartingPlayer());
        if (first < 0 || order.contains(-1) || order.size() != seats.size())
            throw new IllegalStateException("Incomplete seat mapping");
        return new LiveSaveDisk(SaveDisk.capture(game, true), order, first, decks,
                game.getPlayers().stream().map(p -> p.getTurn()).toList());
    }

    void write(Path file) throws Exception {
        Path tmp = Files.createTempFile(file.toAbsolutePath().getParent(), "disk-", ".tmp");
        try {
            Files.writeString(tmp, new Gson().toJson(this));
            Files.move(tmp, file);
        } finally {
            Files.deleteIfExists(tmp);
        }
    }

    static LiveSaveDisk read(Path file) throws Exception {
        return new Gson().fromJson(Files.readString(file), LiveSaveDisk.class);
    }

    // Called on the game thread before any client can see a snapshot. Skip the normal
    // toss, opening draws and mulligans. Keep each controller bound to its original seat.
    Game restore(List<RegisteredPlayer> seats, List<String> manifest, List<BridgeGuiGame> views) throws Exception {
        if (!decks.equals(manifest) || order.size() != seats.size() || order.stream().distinct().count() != seats.size())
            throw new IllegalArgumentException("Different decks or seats");
        var sorted = new ArrayList<RegisteredPlayer>();
        for (int index : order) sorted.add(seats.get(index));
        var rules = BridgeMain.commanderRules();
        rules.setAppliedVariants(EnumSet.of(GameType.Commander));
        Game game = new Match(rules, sorted, "Restored Commander").createGame();
        if (!state.seats().equals(game.getPlayers().stream().map(p -> p.getName()).toList()))
            throw new IllegalArgumentException("Seat order changed");
        game.setAge(GameStage.Play);
        game.setStartingPlayer(game.getPlayers().get(first));
        for (var player : game.getPlayers()) {
            var gui = views.get(seats.indexOf(player.getRegisteredPlayer()));
            var controller = (PlayerControllerHuman) player.getController();
            controller.setGui(gui);
            gui.setGameView(game.getView());
            gui.setOriginalGameController(player.getView(), controller);
            game.subscribeToEvents(new FControlGameEventHandler(controller));
            game.subscribeToEvents(controller.getYieldController());
            player.updateOpponentsForView();
        }
        game.getPhaseHandler().setupFirstTurn(game.getStartingPlayer(), () -> {
            try { state.restoreIntoFreshGame(game); }
            catch (Exception error) { throw new IllegalStateException("Restore failed", error); }
        });
        for (int i = 0; i < turns.size(); i++) {
            var player = game.getPlayers().get(i);
            int count = turns.get(i);
            if (count < player.getTurn() || count > 100000) throw new IllegalArgumentException("Invalid turn count");
            while (player.getTurn() < count) player.incrementTurn();
        }
        if (!equals(capture(game, seats, manifest))) throw new IllegalStateException("Restored checkpoint differs");
        for (var gui : views) {
            gui.pendingDraws.clear();
            gui.openingHandComplete = true;
        }
        return game;
    }
}
