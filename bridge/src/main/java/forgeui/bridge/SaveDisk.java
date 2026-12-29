package forgeui.bridge;

import forge.game.Game;
import forge.game.GameState;
import java.util.ArrayList;
import java.util.List;

/** Experimental, host-private checkpoint. Only load trusted local fixtures into a disposable game.
 * Forge's puzzle loader can execute scripted abilities. Never accept this format over the network.
 */
record SaveDisk(int version, List<String> seats, String board, List<Commander> commanders) {
    record Commander(int owner, String name, int casts, List<Integer> damage) {}

    // Caller must hold a stable priority input and exclude concurrent actions throughout capture.
    static SaveDisk capture(Game game, boolean idlePriorityInput) {
        var phase = game.getPhaseHandler();
        var stack = game.getStack();
        if (!idlePriorityInput || game.isGameOver() || phase.getPhase() == null || !phase.getPhase().isMain()
                || phase.getPlayerTurn() == null || phase.getPriorityPlayer() != phase.getPlayerTurn()
                || phase.inCombat() || stack.hasSimultaneousStackEntries()
                || !stack.isEmpty() || stack.isFrozen() || stack.isResolving()) {
            throw new IllegalStateException("Cannot save at " + phase.getPhase() + ", gameOver=" + game.isGameOver()
                    + ", frozen=" + stack.isFrozen() + ", resolving=" + stack.isResolving() + ", empty=" + stack.isEmpty());
        }
        if (!game.getLostPlayers().isEmpty()) throw new IllegalStateException("Eliminated seats unsupported");
        var state = new GameState();
        state.initFromGame(game);
        var stats = new ArrayList<Commander>();
        var players = game.getPlayers();
        for (int i = 0; i < players.size(); i++) {
            var owner = players.get(i);
            if (owner.getCommanders().size() != 1) throw new IllegalStateException("Expected one commander per seat");
            var card = owner.getCommanders().get(0);
            stats.add(new Commander(i, card.getName(), owner.getCommanderCast(card),
                    players.stream().map(p -> p.getCommanderDamage(card)).toList()));
        }
        return new SaveDisk(1, names(game), stableIds(state.toString()), List.copyOf(stats));
    }

    // Forge allocates new instance IDs during import. Preserve all links, including
    // forward references, while numbering the exported cards in zone order.
    private static String stableIds(String board) {
        var ids = new java.util.HashMap<String,String>();
        var definitions = java.util.regex.Pattern.compile("\\|Id:(\\d+)").matcher(board);
        while (definitions.find()) {
            if (ids.put(definitions.group(1), Integer.toString(ids.size() + 1)) != null)
                throw new IllegalStateException("Duplicate card identity");
        }
        return java.util.regex.Pattern.compile(
                "(\\|(?:Id|AttachedTo|ExiledWith|ChosenCards|RememberedCards|Imprinting):)(\\d+(?:,\\d+)*)")
                .matcher(board).replaceAll(link -> {
                    var values = link.group(2).split(",");
                    for (int i = 0; i < values.length; i++) {
                        values[i] = ids.get(values[i]);
                        if (values[i] == null) throw new IllegalStateException("Missing linked card");
                    }
                    return link.group(1) + String.join(",", values);
                });
    }

    private static List<String> names(Game game) {
        return game.getPlayers().stream().map(p -> p.getName()).toList();
    }

    void restoreIntoFreshGame(Game game) throws Exception {
        if (!forge.util.ThreadUtil.isGameThread()) throw new IllegalStateException("Restore on Forge game thread");
        if (version != 1 || !names(game).equals(seats) || commanders.size() != seats.size())
            throw new IllegalArgumentException("Incompatible save or seat order");
        var state = new GameState();
        // Text, not bytes: Forge decodes streams with the platform charset, which on Windows
        // garbles accented names ("Hapless Attach\u00e9") and silently drops the card.
        state.parse(board.lines().toList());
        state.applyToGame(game);
        var players = game.getPlayers();
        for (int i = 0; i < players.size(); i++) {
            var owner = players.get(i);
            var stat = commanders.get(i);
            if (stat.owner != i || owner.getCommanders().size() != 1 || stat.damage.size() != players.size()
                    || stat.casts < 0 || stat.casts > 10000 || stat.damage.stream().anyMatch(n -> n < 0))
                throw new IllegalArgumentException("Invalid commander data");
            var card = owner.getCommanders().get(0);
            if (!card.getName().equals(stat.name)) throw new IllegalArgumentException("Commander mismatch");
            for (int cast = 0; cast < stat.casts; cast++) owner.incCommanderCast(card);
            for (int j = 0; j < players.size(); j++) {
                int amount = stat.damage.get(j);
                if (amount > 0) players.get(j).addCommanderDamage(card, amount);
            }
        }
        players.forEach(forge.game.player.SaveDiskViews::refresh);
        game.getStack().unfreezeStack();
        game.getPhaseHandler().resetPriority();
        game.updateTurnForView();
        game.updatePhaseForView();
        game.updatePlayerTurnForView();
    }
}
