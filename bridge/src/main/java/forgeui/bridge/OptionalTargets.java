package forgeui.bridge;

import forge.game.card.CardView;
import forge.game.keyword.Keyword;
import forge.game.player.PlayerView;
import forge.game.spellability.SpellAbility;
import forge.game.trigger.TriggerType;
import forge.game.trigger.WrappedAbility;
import forge.gamemodes.match.input.Input;
import forge.gamemodes.match.input.InputConfirm;
import forge.gamemodes.match.input.InputSelectTargets;
import forge.player.PlayerControllerHuman;

import java.util.Collections;
import java.util.Comparator;
import java.util.IdentityHashMap;
import java.util.Map;

/**
 * "You may have target ..." triggers (Duelist's Heritage). Forge wants a target first and asks
 * whether to use the trigger only on resolution. A seat answers both at the target question; the
 * second answer is kept for that exact ability object, never matched by card or wording.
 */
final class OptionalTargets {
    private final Map<SpellAbility, Boolean> answers = Collections.synchronizedMap(new IdentityHashMap<>());

    /** The one-target "you may" trigger this input is choosing for, or null to leave Forge's own order. */
    static SpellAbility declinable(Input input, PlayerControllerHuman human) {
        if (!(input instanceof InputSelectTargets) || human == null) return null;
        SpellAbility asked = ability(input, InputSelectTargets.class);
        if (asked == null) return null;
        SpellAbility effect = unwrap(asked);
        var trigger = effect.getTrigger();
        if (trigger == null || !effect.isOptionalTrigger() || effect.getParent() != null
                || !"You".equals(trigger.getParam("OptionalDecider"))
                || !human.getPlayer().equals(effect.getActivatingPlayer())) return null;
        // Forge declines a trigger with a cost by not paying it, and never asks the yes/no.
        if (effect.hasParam("Cost") && !"0".equals(effect.getParam("Cost"))) return null;
        if (effect.getMinTargets() != 1 || effect.getMaxTargets() != 1 || !effect.getTargets().isEmpty()) return null;
        for (SpellAbility sub = effect.getSubAbility(); sub != null; sub = sub.getSubAbility()) {
            if (sub.usesTargeting()) return null;
        }
        return effect;
    }

    void answer(SpellAbility effect, boolean use) { answers.put(effect, use); }
    void forget(SpellAbility effect) { answers.remove(effect); }

    /** The answer already given for the trigger Forge is now confirming; null when it must be asked. */
    Boolean take(Input input) {
        if (!(input instanceof InputConfirm)) return null;
        return ability(input, InputConfirm.class) instanceof WrappedAbility trigger && trigger.getDecider() != null
                ? answers.remove(trigger.getWrappedAbility()) : null;
    }

    /** Forge needs a target even for a declined trigger: prefer one that does not react to being targeted. */
    static CardView quietTarget(PlayerControllerHuman human, java.util.List<CardView> legal) {
        return legal.stream().min(Comparator.comparing(view -> {
            var card = human.getGame().findByView(view);
            return card != null && (card.hasKeyword(Keyword.WARD) || card.getTriggers().stream().anyMatch(trigger ->
                    trigger.getMode() == TriggerType.BecomesTarget || trigger.getMode() == TriggerType.BecomesTargetOnce));
        })).orElse(null);
    }

    static PlayerView anyPlayer(java.util.List<?> legal) {
        return legal.stream().filter(PlayerView.class::isInstance).map(PlayerView.class::cast).findFirst().orElse(null);
    }

    private static SpellAbility unwrap(SpellAbility ability) {
        return ability instanceof WrappedAbility wrapper ? wrapper.getWrappedAbility() : ability;
    }

    private static SpellAbility ability(Input input, Class<?> type) {
        try {
            var field = type.getDeclaredField("sa");
            field.setAccessible(true);
            return field.get(input) instanceof SpellAbility ability ? ability : null;
        } catch (ReflectiveOperationException | RuntimeException e) {
            return null; // A Forge update renamed the field: its own two questions remain.
        }
    }
}
