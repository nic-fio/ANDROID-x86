package org.chuwiandroid.provaesc;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.view.KeyEvent;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;

/**
 * App di prova per prova-esc.sh. Gestisce Esc da se': lo consuma (return true) e scrive
 * "ESC_CONSUMATO" nel registro (tag ProvaEsc). Un "indietro" lo riceve da un callback che scrive
 * "BACK_RICEVUTO" e NON chiude l'attivita': cosi' la prova vede se Esc e' stato trasformato in BACK
 * (non deve) e puo' controllare che il canale di BACK funzioni davvero (tasto 4 di controllo).
 */
public class ProvaEscActivity extends Activity {
    private static final String TAG = "ProvaEsc";

    private final OnBackInvokedCallback mBack = () -> Log.i(TAG, "BACK_RICEVUTO");

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getOnBackInvokedDispatcher()
                .registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, mBack);
        Log.i(TAG, "PRONTA");
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_ESCAPE) {
            Log.i(TAG, "ESC_CONSUMATO");
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    @Override
    public boolean onKeyUp(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_ESCAPE) {
            return true;
        }
        return super.onKeyUp(keyCode, event);
    }
}
