package forge.game.player;

/** Player.addCommanderDamage changes the rules ledger without refreshing its public view. */
public final class SaveDiskViews {
    private SaveDiskViews() {}
    public static void refresh(Player player) {
        player.getView().updateCommanderDamage(player);
    }
}
