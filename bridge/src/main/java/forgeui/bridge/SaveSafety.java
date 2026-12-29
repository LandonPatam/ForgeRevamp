package forgeui.bridge;

import forge.game.Game;
import forge.game.phase.Phase;
import forge.game.phase.PhaseHandler;
import forge.game.trigger.TriggerHandler;
import java.util.Collection;
import java.util.List;
import java.util.Map;

/** The pinned Forge puzzle exporter silently omits queued effects. Fail closed if
 * the underlying queues change shape on an engine upgrade. Never run the commands. */
final class SaveSafety {
    private SaveSafety() {}

    static void check(Game game) {
        if (game.getMonarch() != null || game.getHasInitiative() != null || game.getDayTime() != null)
            throw new IllegalStateException("Cannot save monarch, initiative or day/night yet.");
        empty(game.getTriggerHandler(), TriggerHandler.class, "delayedTriggers", "thisTurnDelayedTriggers",
                "playerDefinedDelayedTriggers", "waitingTriggers");
        empty(game.getPhaseHandler(), PhaseHandler.class, "extraTurns", "extraPhases");
        for (Phase phase : List.of(game.getUntap(), game.getUpkeep(), game.getBeginOfCombat(),
                game.getEndOfCombat(), game.getEndOfTurn(), game.getCleanup()))
            empty(phase, Phase.class, "at", "until", "untilMap", "untilEndMap", "registerMap");
    }

    private static void empty(Object source, Class<?> owner, String... names) {
        for (String name : names) {
            try {
                var field = owner.getDeclaredField(name);
                field.setAccessible(true);
                Object queue = field.get(source);
                if (queue instanceof Collection<?> c && c.isEmpty()
                        || queue instanceof Map<?, ?> m && m.isEmpty()
                        || queue instanceof com.google.common.collect.Multimap<?, ?> mm && mm.isEmpty()) continue;
                throw new IllegalStateException("A delayed effect, temporary change or extra phase is pending. Try a later turn.");
            } catch (ReflectiveOperationException error) {
                throw new IllegalStateException("Cannot verify this version of Forge.", error);
            }
        }
    }
}
