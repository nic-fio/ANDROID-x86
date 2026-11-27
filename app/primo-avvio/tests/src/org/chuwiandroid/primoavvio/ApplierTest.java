package org.chuwiandroid.primoavvio;

import static com.google.common.truth.Truth.assertThat;

import android.content.Context;
import android.os.SystemProperties;
import android.provider.Settings;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import com.android.internal.app.LocalePicker;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.Locale;

/**
 * Prova di applicazione sul dispositivo vero: CAMBIA davvero lingua, fuso e i due indicatori di
 * configurazione, poi rimette tutto com'era. Da lanciare solo su emulatore o dispositivo di
 * prova, mai su uno in uso.
 */
@RunWith(AndroidJUnit4.class)
public class ApplierTest {

    private Context mContext;
    private Locale mOldLocale;
    private String mOldZone;
    private int mOldAutoZone;
    private int mOldProvisioned;
    private int mOldSetupComplete;

    @Before
    public void salvaStato() {
        mContext = InstrumentationRegistry.getInstrumentation().getContext();
        mOldLocale = LocalePicker.getLocales().get(0);
        mOldZone = SystemProperties.get("persist.sys.timezone", "UTC");
        mOldAutoZone = Settings.Global.getInt(mContext.getContentResolver(),
                Settings.Global.AUTO_TIME_ZONE, 1);
        mOldProvisioned = Settings.Global.getInt(mContext.getContentResolver(),
                Settings.Global.DEVICE_PROVISIONED, 0);
        mOldSetupComplete = Settings.Secure.getInt(mContext.getContentResolver(),
                Settings.Secure.USER_SETUP_COMPLETE, 0);
    }

    @After
    public void ripristinaStato() {
        LocalePicker.updateLocale(mOldLocale);
        android.app.AlarmManager am = mContext.getSystemService(android.app.AlarmManager.class);
        am.setTimeZone(mOldZone);
        Settings.Global.putInt(mContext.getContentResolver(), Settings.Global.AUTO_TIME_ZONE,
                mOldAutoZone);
        Settings.Global.putInt(mContext.getContentResolver(), Settings.Global.DEVICE_PROVISIONED,
                mOldProvisioned);
        Settings.Secure.putInt(mContext.getContentResolver(), Settings.Secure.USER_SETUP_COMPLETE,
                mOldSetupComplete);
    }

    @Test
    public void applicaItalianoRomaESegnaConfigurato() {
        int failures = Applier.apply(mContext, Locale.forLanguageTag("it-IT"), "Europe/Rome", null);

        assertThat(failures).isEqualTo(0);
        assertThat(LocalePicker.getLocales().get(0).getLanguage()).isEqualTo("it");
        assertThat(SystemProperties.get("persist.sys.timezone")).isEqualTo("Europe/Rome");
        assertThat(Settings.Global.getInt(mContext.getContentResolver(),
                Settings.Global.AUTO_TIME_ZONE, 1)).isEqualTo(0);
        assertThat(Settings.Global.getInt(mContext.getContentResolver(),
                Settings.Global.DEVICE_PROVISIONED, 0)).isEqualTo(1);
        assertThat(Settings.Secure.getInt(mContext.getContentResolver(),
                Settings.Secure.USER_SETUP_COMPLETE, 0)).isEqualTo(1);
    }

    @Test
    public void saltaLasciaInglesEUtc() {
        // Si parte da uno stato diverso, per vedere che "salta" lo riporta a inglese e UTC.
        Applier.apply(mContext, Locale.forLanguageTag("it-IT"), "Europe/Rome", null);

        int failures = Applier.skip(mContext);

        assertThat(failures).isEqualTo(0);
        assertThat(LocalePicker.getLocales().get(0).getLanguage()).isEqualTo("en");
        assertThat(SystemProperties.get("persist.sys.timezone")).isEqualTo("UTC");
        assertThat(Settings.Global.getInt(mContext.getContentResolver(),
                Settings.Global.DEVICE_PROVISIONED, 0)).isEqualTo(1);
    }
}
