package org.chuwiandroid.installa;

import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.SystemProperties;
import android.util.Log;

/**
 * Accende l'icona dell'installatore solo in live. L'attivita' e' spenta nel manifesto (android:enabled="false"); a ogni avvio
 * questo ricevitore la accende se la riga di comando del kernel aveva androidboot.chuwi_live=1 (proprieta' ro.boot.chuwi_live,
 * messa dal menu di avvio della live) e la tiene spenta altrimenti, cioe' nel sistema installato (li' la proprieta' manca).
 * In live /data sta in RAM: lo stato "acceso" non sopravvive a un riavvio, e si riaccende da solo.
 */
public class LiveReceiver extends BroadcastReceiver {
    static final String TAG = "ChuwiInstalla";

    static boolean inLive() {
        return "1".equals(SystemProperties.get("ro.boot.chuwi_live", ""));
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        PackageManager pm = context.getPackageManager();
        ComponentName cn = new ComponentName(context, InstallaActivity.class);
        boolean live = inLive();
        int voluto = live ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED : PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
        if (pm.getComponentEnabledSetting(cn) != voluto) {
            pm.setComponentEnabledSetting(cn, voluto, PackageManager.DONT_KILL_APP);
        }
        Log.i(TAG, "ICONA " + (live ? "ACCESA (live)" : "SPENTA (sistema installato)"));
    }
}
