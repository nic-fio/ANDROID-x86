package org.chuwiandroid.primoavvio;

import android.app.AlarmManager;
import android.content.Context;
import android.hardware.input.InputManagerGlobal;
import android.provider.Settings;
import android.util.Log;
import android.view.InputDevice;

import com.android.internal.app.LocalePicker;

import java.util.Locale;

/**
 * Applica le scelte a tutto il sistema. Ogni passo è indipendente: se uno fallisce lo si registra
 * e si prosegue, perché una maschera che si blocca a metà lascerebbe il dispositivo inutilizzabile.
 * Non usa risorse né interfaccia, così si può provare da una strumentazione.
 */
final class Applier {

    static final String TAG = "PrimoAvvio";

    private Applier() {
    }

    /**
     * Applica lingua, fuso e (se non null) disposizione della tastiera fisica, poi segna il
     * dispositivo come configurato. Va chiamato fuori dal thread dell'interfaccia: il cambio di
     * lingua blocca il sistema per un attimo.
     *
     * @return numero di passi falliti (0 = tutto riuscito)
     */
    static int apply(Context context, Locale locale, String timeZoneId,
            String keyboardLayoutDescriptor) {
        int failures = 0;

        // 1. Fuso orario. Prima si spegne il rilevamento automatico, altrimenti potrebbe
        // rimettere un altro fuso subito dopo (nella live non c'è rete né posizione, ma
        // l'immagine generica non lo sa).
        try {
            Settings.Global.putInt(context.getContentResolver(), Settings.Global.AUTO_TIME_ZONE, 0);
            context.getSystemService(AlarmManager.class).setTimeZone(timeZoneId);
        } catch (RuntimeException e) {
            Log.e(TAG, "Fuso orario non applicato: " + timeZoneId, e);
            failures++;
        }

        // 2. Tastiera fisica: per ogni tastiera completa presente adesso.
        if (keyboardLayoutDescriptor != null) {
            try {
                failures += applyKeyboardLayout(keyboardLayoutDescriptor);
            } catch (RuntimeException e) {
                Log.e(TAG, "Disposizione tastiera non applicata: " + keyboardLayoutDescriptor, e);
                failures++;
            }
        }

        // 3. Lingua del sistema. Ultima delle scelte perché è la più lenta; la lingua della
        // tastiera a schermo la segue da sola (sottotipi "impliciti" dell'editor di testo).
        try {
            LocalePicker.updateLocale(locale);
        } catch (RuntimeException e) {
            Log.e(TAG, "Lingua non applicata: " + locale, e);
            failures++;
        }

        // 4. Dispositivo configurato. Come Provision: DEVICE_PROVISIONED e USER_SETUP_COMPLETE.
        markProvisioned(context);
        return failures;
    }

    /** "Salta": inglese, UTC, nessuna forzatura della tastiera. */
    static int skip(Context context) {
        return apply(context, LocaleOptions.DEFAULT_LOCALE, TimeZoneOptions.UTC, null);
    }

    /** Segna il dispositivo come configurato. */
    static void markProvisioned(Context context) {
        Settings.Global.putInt(context.getContentResolver(), Settings.Global.DEVICE_PROVISIONED, 1);
        Settings.Secure.putInt(context.getContentResolver(), Settings.Secure.USER_SETUP_COMPLETE,
                1);
    }

    /**
     * Forza la disposizione su ogni tastiera completa (non virtuale) collegata ora. Il sistema
     * ricorda la scelta per modello (vendor e prodotto), quindi vale anche per lo stesso modello
     * ricollegato più tardi. Altre tastiere collegate dopo seguono la scelta automatica del
     * sistema, basata sulla lingua.
     *
     * @return numero di tastiere per cui la chiamata è fallita
     */
    private static int applyKeyboardLayout(String descriptor) {
        int failures = 0;
        InputManagerGlobal global = InputManagerGlobal.getInstance();
        for (int id : InputDevice.getDeviceIds()) {
            InputDevice device = InputDevice.getDevice(id);
            if (device == null || device.isVirtual() || !device.isFullKeyboard()) {
                continue;
            }
            try {
                global.setKeyboardLayoutOverrideForInputDevice(device.getIdentifier(),
                        descriptor);
            } catch (RuntimeException e) {
                Log.e(TAG, "Tastiera " + device.getName() + " non configurata", e);
                failures++;
            }
        }
        return failures;
    }
}
