package org.chuwiandroid.provatastiera;

import android.app.Activity;
import android.content.res.Configuration;
import android.os.Bundle;
import android.util.Log;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;

/**
 * Attivita' di prova per script/prove/prova-tastiera-schermo.sh: un solo campo di testo, con il fuoco
 * e la tastiera a schermo richiesta (stateAlwaysVisible + showSoftInput). Scrive nel registro (tag
 * ProvaTastiera) la configurazione che Android vede: "keyboard" (1 = nessuna tastiera, 2 = QWERTY) e
 * "hardKeyboardHidden"; la prova li confronta con lo stato della tastiera a schermo (dumpsys input_method).
 */
public class ProvaTastieraActivity extends Activity {
    private static final String TAG = "ProvaTastiera";
    private EditText mCampo;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        mCampo = new EditText(this);
        mCampo.setHint("prova tastiera");
        mCampo.setSingleLine(true);
        setContentView(mCampo);
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (!hasFocus) {
            return;
        }
        mCampo.requestFocus();
        InputMethodManager imm = getSystemService(InputMethodManager.class);
        imm.showSoftInput(mCampo, 0);
        Configuration c = getResources().getConfiguration();
        Log.i(TAG, "FUOCO keyboard=" + c.keyboard + " hardKeyboardHidden=" + c.hardKeyboardHidden);
    }
}
