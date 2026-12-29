package forgeui.bridge;

import com.google.gson.Gson;
import forge.StaticData;
import forge.deck.Deck;
import forge.deck.DeckSection;
import forge.game.Game;
import forge.game.GameState;
import forge.game.Match;
import forge.game.player.RegisteredPlayer;
import forge.game.zone.ZoneType;
import forge.gui.GuiBase;
import forge.model.FModel;
import forge.player.LobbyPlayerHuman;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

public final class SaveDiskCheck {
    private static final String POSITION = """
            activeplayer=p1
            activephase=MAIN2
            turn=12
            p0life=17
            p0command=Isamaru, Hound of Konda|IsCommander
            p0hand=Plains;Disenchant
            p0library=Plains;Serra Angel;Sol Ring
            p0battlefield=Plains|Tapped;Savannah Lions|Id:89|Counters:P1P1=2;Bonesplitter|AttachedTo:89;Holy Strength|AttachedTo:89
            p1life=31
            p1landsplayed=1
            p1command=Krenko, Mob Boss|IsCommander
            p1hand=Lightning Bolt
            p1library=Mountain;Shock;Mountain
            p1graveyard=Goblin Guide
            p2life=26
            p2command=Isamaru, Hound of Konda|IsCommander
            p2hand=Wrath of God
            p2library=Sol Ring;Plains;Serra Angel
            p2exile=Swords to Plowshares
            p2graveyard=Lim-D\u00fbl the Necromancer
            """;

    private static Game fresh() {
        var regs = new ArrayList<RegisteredPlayer>();
        for (String name : List.of("Host", "Second", "Third")) {
            var deck = new Deck(name);
            var cards = StaticData.instance().getCommonCards();
            boolean red = name.equals("Second");
            deck.getOrCreate(DeckSection.Commander).add(cards.getCard(red ? "Krenko, Mob Boss" : "Isamaru, Hound of Konda"));
            deck.getMain().add(cards.getCard(red ? "Mountain" : "Plains"), 99);
            var seat = RegisteredPlayer.forCommander(deck);
            seat.setPlayer(new LobbyPlayerHuman(name));
            regs.add(seat);
        }
        return new Match(BridgeMain.commanderRules(), regs, "Save check").createGame();
    }

    private static void blocked(Game game, boolean idle) {
        try { SaveDisk.capture(game, idle); }
        catch (IllegalStateException expected) { return; }
        throw new AssertionError("Unsafe save allowed");
    }

    private static void run(Path file, boolean writing) throws Exception {
        GuiBase.setInterface(new HeadlessGuiBase("../forge/forge-gui"));
        FModel.initialize(null, null);
        var task = new java.util.concurrent.FutureTask<Void>(() -> { check(file, writing); return null; });
        forge.util.ThreadUtil.invokeInGameThread(task);
        task.get();
    }

    private static void expectZone(Game game, int seat, ZoneType zone, String... names) {
        var actual = game.getPlayers().get(seat).getCardsIn(zone).stream().map(c -> c.getName()).toList();
        if (!actual.equals(List.of(names))) throw new AssertionError("Wrong " + zone + " for seat " + seat);
    }

    private static void check(Path file, boolean writing) throws Exception {
        var game = fresh();
        var players = game.getPlayers();
        var gson = new Gson();
        if (writing) {
            var state = new GameState();
            state.parse(POSITION.lines().toList());
            state.applyToGame(game);
            game.getStack().unfreezeStack();
            game.getPhaseHandler().setPriority(players.get(0));
            blocked(game, true);
            game.getPhaseHandler().resetPriority();
            blocked(game, false);
            game.getStack().setResolving(true);
            blocked(game, true);
            game.getStack().setResolving(false);
            var commander = players.get(0).getCommanders().get(0);
            players.get(0).incCommanderCast(commander);
            players.get(0).incCommanderCast(commander);
            players.get(1).addCommanderDamage(commander, 13);
            players.get(2).addCommanderDamage(commander, 7);
            Files.writeString(file, gson.toJson(SaveDisk.capture(game, true)));
            game.getEndOfTurn().addUntil(() -> {});
            try {
                SaveSafety.check(game);
                throw new AssertionError("Temporary effect was accepted");
            } catch (IllegalStateException expected) {
                if (!expected.getMessage().contains("delayed")) throw expected;
            }
            return;
        }
        var disk = gson.fromJson(Files.readString(file), SaveDisk.class);
        disk.restoreIntoFreshGame(game);
        expectZone(game, 0, ZoneType.Library, "Plains", "Serra Angel", "Sol Ring");
        expectZone(game, 1, ZoneType.Library, "Mountain", "Shock", "Mountain");
        expectZone(game, 2, ZoneType.Library, "Sol Ring", "Plains", "Serra Angel");
        expectZone(game, 0, ZoneType.Hand, "Plains", "Disenchant");
        expectZone(game, 1, ZoneType.Hand, "Lightning Bolt");
        expectZone(game, 2, ZoneType.Hand, "Wrath of God");
        expectZone(game, 1, ZoneType.Graveyard, "Goblin Guide");
        expectZone(game, 2, ZoneType.Exile, "Swords to Plowshares");
        // Accented names survive whatever charset the platform defaults to.
        expectZone(game, 2, ZoneType.Graveyard, "Lim-D\u00fbl the Necromancer");
        var field = players.get(0).getCardsIn(ZoneType.Battlefield);
        if (field.get(2).getEntityAttachedTo() != field.get(1) || field.get(3).getEntityAttachedTo() != field.get(1)
                || field.get(1).getNetPower() != 7 || field.get(1).getNetToughness() != 5)
            throw new AssertionError("Equipment, aura or counters lost");
        if (game.getPhaseHandler().getTurn() != 12 || players.get(1).getLandsPlayedThisTurn() != 1
                || players.get(0).getLife() != 17 || players.get(1).getLife() != 31 || players.get(2).getLife() != 26
                || !players.get(0).getCardsIn(ZoneType.Battlefield).get(0).isTapped())
            throw new AssertionError("Turn, land drop, life totals or tap status lost");
        var restored = SaveDisk.capture(game, true);
        if (!disk.equals(restored)) {
            for (String line : disk.board().lines().toList())
                if (!restored.board().lines().toList().contains(line)) System.err.println("Changed " + line.split("=")[0]);
            throw new AssertionError("Checkpoint did not round trip");
        }
        var commander = players.get(0).getCommanders().get(0);
        if (players.get(0).getCommanderCast(commander) != 2
                || players.get(1).getView().getCommanderDamage(commander.getView()) != 13
                || players.get(2).getCommanderDamage(commander) != 7
                || game.getPhaseHandler().getPriorityPlayer() != players.get(1))
            throw new AssertionError("Commander history or priority lost");
        if (!game.getPhaseHandler().devAdvanceToPhase(forge.game.phase.PhaseType.END_OF_TURN))
            throw new AssertionError("Could not reach end step");
        blocked(game, true);
        System.out.println("Save Disk round trip passed");
    }

    public static void main(String[] args) {
        try { run(Path.of(args[0]), args[1].equals("save")); }
        catch (Throwable error) { error.printStackTrace(); System.exit(1); }
        System.exit(0);
    }
}
