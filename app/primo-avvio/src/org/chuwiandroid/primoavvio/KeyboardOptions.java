package org.chuwiandroid.primoavvio;

import android.content.Context;
import android.hardware.input.InputManager;
import android.hardware.input.KeyboardLayout;
import android.text.TextUtils;

import java.text.Collator;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * Elenco delle disposizioni della tastiera fisica offerte dal sistema
 * ({@link InputManager#getKeyboardLayouts()}) e scelta di quella predefinita per una lingua.
 */
final class KeyboardOptions {

    /** Una voce dell'elenco. {@code layout == null} significa "automatica" (nessuna forzatura). */
    static final class Item {
        final KeyboardLayout layout;
        final String label;

        Item(KeyboardLayout layout, String label) {
            this.layout = layout;
            this.label = label;
        }

        /** Descrittore da passare al sistema; null se automatica. */
        String descriptor() {
            return layout == null ? null : layout.getDescriptor();
        }

        @Override
        public String toString() {
            return label;
        }
    }

    private KeyboardOptions() {
    }

    /** Disposizioni offerte dal sistema (può essere vuoto). */
    static List<KeyboardLayout> loadLayouts(Context context) {
        InputManager im = context.getSystemService(InputManager.class);
        KeyboardLayout[] layouts = im == null ? null : im.getKeyboardLayouts();
        return layouts == null ? new ArrayList<>() : new ArrayList<>(Arrays.asList(layouts));
    }

    /**
     * Costruisce l'elenco mostrato: prima la voce "automatica", poi le disposizioni ordinate per
     * nome.
     *
     * @param autoLabel testo della voce automatica (nella lingua dell'interfaccia)
     */
    static List<Item> build(List<KeyboardLayout> layouts, String autoLabel) {
        List<Item> items = new ArrayList<>();
        final Collator collator = Collator.getInstance();
        List<KeyboardLayout> sorted = new ArrayList<>(layouts);
        Collections.sort(sorted, (a, b) -> collator.compare(a.getLabel(), b.getLabel()));
        items.add(new Item(null, autoLabel));
        for (KeyboardLayout l : sorted) {
            items.add(new Item(l, l.getLabel()));
        }
        return items;
    }

    /**
     * Posizione nell'elenco (già costruito con {@link #build}) della disposizione che meglio
     * corrisponde alla lingua; 0 ("automatica") se nessuna ha la stessa lingua.
     */
    static int indexOfBest(List<Item> items, Locale locale) {
        float bestScore = 0;
        int best = 0;
        for (int i = 1; i < items.size(); i++) {
            float score = score(items.get(i).layout, locale);
            // A parità vince la prima (l'elenco è ordinato per nome).
            if (score > bestScore) {
                bestScore = score;
                best = i;
            }
        }
        return best;
    }

    /**
     * Punteggio di una disposizione per una lingua; 0 = non adatta. Stessa idea della scelta
     * automatica del sistema (KeyboardLayoutManager): la lingua deve coincidere, paese e
     * variante uguali valgono di più, vuoti valgono metà. In più, a parità, si preferiscono le
     * disposizioni "normali" della lingua a quelle alternative (Dvorak, Colemak...).
     */
    static float score(KeyboardLayout layout, Locale locale) {
        float best = 0;
        for (int i = 0; i < layout.getLocales().size(); i++) {
            Locale l = layout.getLocales().get(i);
            if (l == null || !l.getLanguage().equals(locale.getLanguage())) {
                continue;
            }
            float s = 1;
            if (l.getCountry().equals(locale.getCountry())) {
                s += 1;
            } else if (TextUtils.isEmpty(l.getCountry())) {
                s += 0.5f;
            }
            if (l.getVariant().equals(locale.getVariant())) {
                s += 1;
            } else if (TextUtils.isEmpty(l.getVariant())) {
                s += 0.5f;
            }
            if (isAlternativeType(layout.getLayoutType())) {
                s -= 0.25f;
            }
            if (s > best) {
                best = s;
            }
        }
        return best;
    }

    private static boolean isAlternativeType(String layoutType) {
        return KeyboardLayout.LAYOUT_TYPE_DVORAK.equals(layoutType)
                || KeyboardLayout.LAYOUT_TYPE_COLEMAK.equals(layoutType)
                || KeyboardLayout.LAYOUT_TYPE_WORKMAN.equals(layoutType)
                || KeyboardLayout.LAYOUT_TYPE_EXTENDED.equals(layoutType);
    }
}
