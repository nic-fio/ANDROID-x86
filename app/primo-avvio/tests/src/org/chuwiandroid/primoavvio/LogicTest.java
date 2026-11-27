package org.chuwiandroid.primoavvio;

import static com.google.common.truth.Truth.assertThat;

import android.hardware.input.KeyboardLayout;
import android.os.LocaleList;

import androidx.test.ext.junit.runners.AndroidJUnit4;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

/** Prove della parte logica: elenchi e scelte predefinite. Non toccano il sistema. */
@RunWith(AndroidJUnit4.class)
public class LogicTest {

    // ---- Lingue ----

    @Test
    public void lingue_soloQuelleConRisorse_eInglesePresente() {
        List<LocaleOptions.Item> items = LocaleOptions.build(
                new String[] {"en-US", "it-IT", "fr-FR", "de-DE"},
                new String[] {"it", "de"});
        List<String> tags = tagsOf(items);
        assertThat(tags).containsExactly("en-US", "it-IT", "de-DE");
    }

    @Test
    public void lingue_nessunaPseudoLingua() {
        List<LocaleOptions.Item> items = LocaleOptions.build(
                new String[] {"en-US", "en-XA", "ar-XB"},
                new String[] {"en", "ar"});
        assertThat(tagsOf(items)).containsExactly("en-US");
    }

    @Test
    public void lingue_elencoVuotoDaComunqueInglese() {
        List<LocaleOptions.Item> items = LocaleOptions.build(new String[0], new String[0]);
        assertThat(tagsOf(items)).containsExactly("en-US");
        assertThat(LocaleOptions.indexOfDefault(items)).isEqualTo(0);
    }

    @Test
    public void lingue_nomeNellaLinguaStessa() {
        assertThat(LocaleOptions.labelFor(Locale.forLanguageTag("it-IT"))).startsWith("Italiano");
    }

    // ---- Fusi orari ----

    @Test
    public void fusi_predefinitoPerPaese() {
        assertThat(TimeZoneOptions.defaultZoneForCountry("IT")).isEqualTo("Europe/Rome");
        assertThat(TimeZoneOptions.defaultZoneForCountry("it")).isEqualTo("Europe/Rome");
        assertThat(TimeZoneOptions.defaultZoneForCountry("US")).isEqualTo("America/New_York");
    }

    @Test
    public void fusi_paeseVuotoOSconosciutoDaUtc() {
        assertThat(TimeZoneOptions.defaultZoneForCountry("")).isEqualTo("UTC");
        assertThat(TimeZoneOptions.defaultZoneForCountry(null)).isEqualTo("UTC");
        assertThat(TimeZoneOptions.defaultZoneForCountry("ZZ")).isEqualTo("UTC");
    }

    @Test
    public void fusi_elencoContieneRomaEUtcOrdinatoPerScostamento() {
        List<TimeZoneOptions.Item> items = TimeZoneOptions.load(Locale.ITALY, "UTC");
        assertThat(TimeZoneOptions.indexOf(items, "Europe/Rome")).isAtLeast(0);
        assertThat(items.get(TimeZoneOptions.indexOf(items, "Europe/Rome")).id)
                .isEqualTo("Europe/Rome");
        assertThat(items.get(TimeZoneOptions.indexOf(items, "UTC")).id).isEqualTo("UTC");
        for (int i = 1; i < items.size(); i++) {
            assertThat(items.get(i).offsetMillis).isAtLeast(items.get(i - 1).offsetMillis);
        }
        for (TimeZoneOptions.Item item : items) {
            // Ogni voce deve essere un fuso che Java conosce davvero.
            assertThat(Arrays.asList(TimeZone.getAvailableIDs())).contains(item.id);
        }
    }

    @Test
    public void fusi_formatoScostamento() {
        assertThat(TimeZoneOptions.formatOffset(0)).isEqualTo("GMT+00:00");
        assertThat(TimeZoneOptions.formatOffset(3600000)).isEqualTo("GMT+01:00");
        assertThat(TimeZoneOptions.formatOffset(-12600000)).isEqualTo("GMT-03:30");
    }

    // ---- Tastiere ----

    private static KeyboardLayout layout(String descriptor, String label, String localeTag,
            int layoutType) {
        return new KeyboardLayout(descriptor, label, "test", 0,
                LocaleList.forLanguageTags(localeTag), layoutType, -1, -1);
    }

    private static List<KeyboardOptions.Item> items(KeyboardLayout... layouts) {
        return KeyboardOptions.build(Arrays.asList(layouts), "auto");
    }

    @Test
    public void tastiere_primaVoceAutomatica() {
        List<KeyboardOptions.Item> items = items(layout("a", "Italiano", "it-IT", 0));
        assertThat(items.get(0).descriptor()).isNull();
        assertThat(items.get(0).label).isEqualTo("auto");
        assertThat(items).hasSize(2);
    }

    @Test
    public void tastiere_sceglieLaLinguaGiusta() {
        List<KeyboardOptions.Item> items = items(
                layout("us", "English (US)", "en-US", 0),
                layout("it", "Italiano", "it-IT", 0),
                layout("de", "Deutsch", "de-DE", 0));
        int pos = KeyboardOptions.indexOfBest(items, Locale.forLanguageTag("it-IT"));
        assertThat(items.get(pos).descriptor()).isEqualTo("it");
    }

    @Test
    public void tastiere_preferisceIlPaeseUguale() {
        List<KeyboardOptions.Item> items = items(
                layout("us", "English (US)", "en-US", 0),
                layout("gb", "English (UK)", "en-GB", 0));
        int pos = KeyboardOptions.indexOfBest(items, Locale.forLanguageTag("en-GB"));
        assertThat(items.get(pos).descriptor()).isEqualTo("gb");
    }

    @Test
    public void tastiere_nessunaCorrispondenzaRestaAutomatica() {
        List<KeyboardOptions.Item> items = items(layout("us", "English (US)", "en-US", 0));
        assertThat(KeyboardOptions.indexOfBest(items, Locale.forLanguageTag("ja-JP"))).isEqualTo(0);
    }

    private static List<String> tagsOf(List<LocaleOptions.Item> items) {
        List<String> tags = new ArrayList<>();
        for (LocaleOptions.Item item : items) {
            tags.add(item.locale.toLanguageTag());
        }
        return tags;
    }
}
