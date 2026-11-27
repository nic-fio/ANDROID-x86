package org.chuwiandroid.primoavvio;

import android.content.Context;
import android.os.LocaleList;

import com.android.internal.app.LocalePicker;

import java.text.Collator;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * Elenco delle lingue offerte dalla maschera: quelle che il sistema dichiara come supportate
 * ({@code R.array.supported_locales}, via {@link LocalePicker#getSupportedLocales}) e per cui
 * l'immagine contiene davvero risorse tradotte ({@link LocalePicker#getSystemAssetLocales}).
 */
final class LocaleOptions {

    /** Lingua predefinita della maschera. */
    static final Locale DEFAULT_LOCALE = Locale.forLanguageTag("en-US");

    /** Una voce dell'elenco: lingua e nome mostrato (nella lingua stessa). */
    static final class Item {
        final Locale locale;
        final String label;

        Item(Locale locale, String label) {
            this.locale = locale;
            this.label = label;
        }

        @Override
        public String toString() {
            return label;
        }
    }

    private LocaleOptions() {
    }

    /** Carica l'elenco dal sistema. */
    static List<Item> load(Context context) {
        return build(LocalePicker.getSupportedLocales(context),
                LocalePicker.getSystemAssetLocales());
    }

    /**
     * Costruisce l'elenco (parte pura, provabile senza il sistema).
     *
     * @param supportedTags lingue supportate, come tag (es. "it-IT")
     * @param assetLocales lingue con risorse nell'immagine (es. "it", "it-IT", "en_US")
     */
    static List<Item> build(String[] supportedTags, String[] assetLocales) {
        // Lingue (solo codice di lingua) per cui l'immagine ha risorse; l'inglese c'è sempre
        // perché è il testo di base.
        Set<String> availableLanguages = new HashSet<>();
        availableLanguages.add("en");
        if (assetLocales != null) {
            for (String tag : assetLocales) {
                Locale l = Locale.forLanguageTag(tag.replace('_', '-'));
                if (!l.getLanguage().isEmpty()) {
                    availableLanguages.add(l.getLanguage());
                }
            }
        }

        List<Item> items = new ArrayList<>();
        Set<String> seenTags = new HashSet<>();
        if (supportedTags != null) {
            for (String tag : supportedTags) {
                Locale l = Locale.forLanguageTag(tag.replace('_', '-'));
                if (l.getLanguage().isEmpty() || "und".equals(l.getLanguage())) {
                    continue;
                }
                // Niente pseudo-lingue (en-XA, ar-XB, en-XC): servono solo agli sviluppatori.
                if (LocaleList.isPseudoLocale(l)) {
                    continue;
                }
                if (!availableLanguages.contains(l.getLanguage())) {
                    continue;
                }
                if (seenTags.add(l.toLanguageTag())) {
                    items.add(new Item(l, labelFor(l)));
                }
            }
        }
        // Garanzia: l'inglese predefinito è sempre presente anche se l'elenco di sistema è vuoto.
        if (seenTags.add(DEFAULT_LOCALE.toLanguageTag())) {
            items.add(new Item(DEFAULT_LOCALE, labelFor(DEFAULT_LOCALE)));
        }

        final Collator collator = Collator.getInstance();
        Collections.sort(items, (a, b) -> collator.compare(a.label, b.label));
        return items;
    }

    /** Posizione della lingua predefinita (en-US; altrimenti la prima inglese; altrimenti 0). */
    static int indexOfDefault(List<Item> items) {
        for (int i = 0; i < items.size(); i++) {
            if (items.get(i).locale.toLanguageTag().equals(DEFAULT_LOCALE.toLanguageTag())) {
                return i;
            }
        }
        for (int i = 0; i < items.size(); i++) {
            if ("en".equals(items.get(i).locale.getLanguage())) {
                return i;
            }
        }
        return 0;
    }

    /** Nome della lingua scritto nella lingua stessa, con l'iniziale maiuscola. */
    static String labelFor(Locale locale) {
        String name = locale.getDisplayName(locale);
        if (name.isEmpty()) {
            return locale.toLanguageTag();
        }
        return name.substring(0, 1).toUpperCase(locale) + name.substring(1);
    }
}
