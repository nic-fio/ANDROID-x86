package org.chuwiandroid.primoavvio;

import android.icu.text.TimeZoneNames;

import com.android.i18n.timezone.CountryTimeZones;
import com.android.i18n.timezone.CountryZonesFinder;
import com.android.i18n.timezone.TimeZoneFinder;

import java.text.Collator;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import java.util.TimeZone;

/**
 * Elenco dei fusi orari (uno per ogni zona dei dati di fuso del sistema, come fa Impostazioni) e
 * scelta del fuso più probabile per un paese.
 */
final class TimeZoneOptions {

    /** Fuso usato quando non si sa nulla di meglio. */
    static final String UTC = "UTC";

    /** Una voce dell'elenco. */
    static final class Item {
        final String id;
        final String label;
        final int offsetMillis;

        Item(String id, String label, int offsetMillis) {
            this.id = id;
            this.label = label;
            this.offsetMillis = offsetMillis;
        }

        @Override
        public String toString() {
            return label;
        }
    }

    private TimeZoneOptions() {
    }

    /**
     * Elenco ordinato per scostamento e poi per nome, con i nomi nella lingua data.
     *
     * @param utcLabel testo della voce UTC (nella lingua dell'interfaccia)
     */
    static List<Item> load(Locale uiLocale, String utcLabel) {
        final long now = System.currentTimeMillis();
        TimeZoneNames names = TimeZoneNames.getInstance(uiLocale);
        List<Item> items = new ArrayList<>();
        Set<String> seen = new HashSet<>();

        CountryZonesFinder finder = TimeZoneFinder.getInstance().getCountryZonesFinder();
        if (finder != null) {
            for (String iso : finder.lookupAllCountryIsoCodes()) {
                CountryTimeZones country = finder.lookupCountryTimeZones(iso);
                if (country == null) {
                    continue;
                }
                String countryName = countryName(iso, uiLocale);
                for (CountryTimeZones.TimeZoneMapping m : country.getTimeZoneMappings()) {
                    if (!m.isShownInPickerAt(Instant.ofEpochMilli(now))) {
                        continue;
                    }
                    String id = m.getTimeZoneId();
                    if (!seen.add(id)) {
                        continue;
                    }
                    String city = names.getExemplarLocationName(id);
                    if (city == null || city.isEmpty()) {
                        city = id.substring(id.lastIndexOf('/') + 1).replace('_', ' ');
                    }
                    String place = countryName.isEmpty() ? city : city + ", " + countryName;
                    items.add(item(id, place, now));
                }
            }
        }
        if (items.isEmpty()) {
            // Ripiego: i dati di fuso non sono leggibili; si usano gli identificatori di Java.
            for (String id : TimeZone.getAvailableIDs()) {
                if (id.contains("/") && !id.startsWith("Etc/") && !id.startsWith("SystemV/")
                        && seen.add(id)) {
                    items.add(item(id, id.replace('_', ' '), now));
                }
            }
        }
        if (seen.add(UTC)) {
            items.add(item(UTC, utcLabel, now));
        }

        final Collator collator = Collator.getInstance(uiLocale);
        Collections.sort(items, (a, b) -> {
            if (a.offsetMillis != b.offsetMillis) {
                return Integer.compare(a.offsetMillis, b.offsetMillis);
            }
            return collator.compare(a.label, b.label);
        });
        return items;
    }

    /** Posizione del fuso con l'identificatore dato; se manca, quella di UTC; altrimenti 0. */
    static int indexOf(List<Item> items, String id) {
        int utc = 0;
        for (int i = 0; i < items.size(); i++) {
            if (items.get(i).id.equals(id)) {
                return i;
            }
            if (items.get(i).id.equals(UTC)) {
                utc = i;
            }
        }
        return utc;
    }

    /**
     * Fuso più probabile per il paese (codice ISO a due lettere, qualunque maiuscole): quello
     * predefinito dei dati di fuso del sistema (es. IT -> Europe/Rome, US -> America/New_York).
     * UTC se il paese è vuoto o sconosciuto.
     */
    static String defaultZoneForCountry(String countryIso) {
        if (countryIso == null || countryIso.isEmpty()) {
            return UTC;
        }
        CountryZonesFinder finder = TimeZoneFinder.getInstance().getCountryZonesFinder();
        if (finder == null) {
            return UTC;
        }
        CountryTimeZones country = finder.lookupCountryTimeZones(countryIso);
        if (country == null || country.getDefaultTimeZoneId() == null) {
            return UTC;
        }
        return country.getDefaultTimeZoneId();
    }

    private static Item item(String id, String place, long now) {
        int offset = TimeZone.getTimeZone(id).getOffset(now);
        return new Item(id, "(" + formatOffset(offset) + ") " + place, offset);
    }

    /** Scostamento nella forma "GMT+01:00". */
    static String formatOffset(int offsetMillis) {
        int minutes = Math.abs(offsetMillis) / 60000;
        return String.format(Locale.ROOT, "GMT%s%02d:%02d", offsetMillis < 0 ? "-" : "+",
                minutes / 60, minutes % 60);
    }

    private static String countryName(String iso, Locale uiLocale) {
        try {
            String name = new Locale.Builder().setRegion(iso.toUpperCase(Locale.ROOT)).build()
                    .getDisplayCountry(uiLocale);
            return name == null ? "" : name;
        } catch (RuntimeException e) {
            return "";
        }
    }
}
