package org.chuwiandroid.provagiro;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.widget.TextView;

public class ProvaGiroActivity extends Activity {
    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        TextView t = new TextView(this);
        t.setText("ProvaGiro: APK di prova avviato");
        t.setTextSize(24);
        setContentView(t);
        Log.i("ProvaGiro", "AVVIATA");
    }
}
