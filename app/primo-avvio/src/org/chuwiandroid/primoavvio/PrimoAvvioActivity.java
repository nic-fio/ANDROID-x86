package org.chuwiandroid.primoavvio;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.content.res.Resources;
import android.hardware.input.KeyboardLayout;
import android.os.Bundle;
import android.provider.Settings;
import android.text.TextUtils;
import android.util.DisplayMetrics;
import android.util.Log;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.Spinner;
import android.widget.TextView;

import java.util.List;
import java.util.Locale;

/**
 * Maschera di primo avvio: una sola schermata con lingua, tastiera fisica e fuso orario.
 *
 * <p>Prende il posto di Provision (stessa dichiarazione HOME + SETUP_WIZARD): compare prima della
 * home, applica le scelte, segna il dispositivo come configurato, disattiva sé stessa e lascia il
 * posto alla home. Funziona con il solo tocco e con la sola tastiera/mouse (Tab, frecce, Invio; Ctrl+Invio conferma).
 */
public class PrimoAvvioActivity extends Activity {

    private static final String TAG = Applier.TAG;

    // Elenchi e scelte correnti
    private List<LocaleOptions.Item> mLocales;
    private List<KeyboardLayout> mLayouts;
    private List<KeyboardOptions.Item> mKeyboards;
    private List<TimeZoneOptions.Item> mZones;
    private Locale mLocale = LocaleOptions.DEFAULT_LOCALE;
    private String mZoneId = TimeZoneOptions.UTC;

    // Posizioni attualmente selezionate: servono a distinguere i cambi fatti dall'utente da
    // quelli fatti dal codice (il callback del Spinner arriva in ritardo).
    private int mLocalePos = -1;
    private int mKeyboardPos = -1;
    private int mZonePos = -1;
    // Dopo una scelta esplicita dell'utente, il valore non segue più automaticamente la lingua.
    private boolean mKeyboardTouched;
    private boolean mZoneTouched;
    // Vero dopo il primo cambio di lingua fatto dall'utente: all'inizio il fuso resta UTC.
    private boolean mLocaleChangedByUser;

    private boolean mApplying;

    // Contesto con la lingua scelta: serve a ridisegnare i testi subito, senza toccare ancora
    // la lingua di sistema.
    private Context mUiContext;

    private View mForm;
    private TextView mTitle;
    private TextView mSubtitle;
    private TextView mLabelLanguage;
    private TextView mLabelKeyboard;
    private TextView mLabelTimeZone;
    private TextView mHintKeyboard;
    private Spinner mSpinnerLanguage;
    private Spinner mSpinnerKeyboard;
    private Spinner mSpinnerTimeZone;
    private Button mButtonSkip;
    private Button mButtonConfirm;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // Se il dispositivo risulta gia' configurato la maschera non si mostra: lo stato del pacchetto
        // (attivita' disattivata) viene scritto su disco con qualche secondo di ritardo e un riavvio
        // subito dopo la conferma lo perderebbe, mentre le impostazioni sono scritte quasi subito.
        if (isConfigured()) {
            Log.i(TAG, "Dispositivo gia' configurato: la maschera non si mostra");
            disableSelfAndFinish();
            return;
        }
        setContentView(R.layout.activity_primo_avvio);

        mForm = findViewById(R.id.form);
        mTitle = findViewById(R.id.title);
        mSubtitle = findViewById(R.id.subtitle);
        mLabelLanguage = findViewById(R.id.label_language);
        mLabelKeyboard = findViewById(R.id.label_keyboard);
        mLabelTimeZone = findViewById(R.id.label_timezone);
        mHintKeyboard = findViewById(R.id.hint_keyboard);
        mSpinnerLanguage = findViewById(R.id.spinner_language);
        mSpinnerKeyboard = findViewById(R.id.spinner_keyboard);
        mSpinnerTimeZone = findViewById(R.id.spinner_timezone);
        mButtonSkip = findViewById(R.id.button_skip);
        mButtonConfirm = findViewById(R.id.button_confirm);

        mLocales = LocaleOptions.load(this);
        mLayouts = KeyboardOptions.loadLayouts(this);
        mLocalePos = LocaleOptions.indexOfDefault(mLocales);
        mLocale = mLocales.get(mLocalePos).locale;

        updateUiContext();
        fillLanguage();
        refreshTexts();
        applyFormWidth();

        mSpinnerLanguage.setOnItemSelectedListener(new Selected() {
            @Override
            void onChanged(int position) {
                if (position == mLocalePos) {
                    return;
                }
                mLocalePos = position;
                mLocale = mLocales.get(position).locale;
                onLanguageChanged();
            }
        });
        mSpinnerKeyboard.setOnItemSelectedListener(new Selected() {
            @Override
            void onChanged(int position) {
                if (position == mKeyboardPos) {
                    return;
                }
                mKeyboardPos = position;
                mKeyboardTouched = true;
            }
        });
        mSpinnerTimeZone.setOnItemSelectedListener(new Selected() {
            @Override
            void onChanged(int position) {
                if (position == mZonePos) {
                    return;
                }
                mZonePos = position;
                mZoneId = mZones.get(position).id;
                mZoneTouched = true;
            }
        });

        mButtonConfirm.setOnClickListener(v -> confirm());
        mButtonSkip.setOnClickListener(v -> skip());

        // Con la tastiera il fuoco parte dal primo campo (la lingua): Invio ne apre l'elenco, Tab e
        // frecce portano agli altri campi e ai pulsanti, Ctrl+Invio conferma da qualunque punto.
    }

    /** Vero se DEVICE_PROVISIONED e USER_SETUP_COMPLETE valgono entrambi 1. */
    private boolean isConfigured() {
        return Settings.Global.getInt(getContentResolver(), Settings.Global.DEVICE_PROVISIONED, 0) == 1
                && Settings.Secure.getInt(getContentResolver(), Settings.Secure.USER_SETUP_COMPLETE, 0)
                == 1;
    }

    /** Gestisce Ctrl+Invio come conferma da qualunque punto (Invio semplice apre le liste). */
    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        int code = event.getKeyCode();
        if (event.getAction() == KeyEvent.ACTION_UP
                && (code == KeyEvent.KEYCODE_ENTER || code == KeyEvent.KEYCODE_NUMPAD_ENTER)
                && event.isCtrlPressed()) {
            confirm();
            return true;
        }
        return super.dispatchKeyEvent(event);
    }

    @Override
    public void onConfigurationChanged(Configuration newConfig) {
        super.onConfigurationChanged(newConfig);
        // Rotazione, cambio schermo, tastiera collegata: si ricalcola solo la larghezza.
        applyFormWidth();
    }

    // ---- Interfaccia ----

    /** Ricrea il contesto che risolve le risorse nella lingua scelta. */
    private void updateUiContext() {
        Configuration config = new Configuration(getResources().getConfiguration());
        config.setLocale(mLocale);
        config.setLayoutDirection(mLocale);
        mUiContext = createConfigurationContext(config);
    }

    private void fillLanguage() {
        mSpinnerLanguage.setAdapter(
                new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, mLocales));
        mSpinnerLanguage.setSelection(mLocalePos, false);
    }

    /**
     * Scrive tutti i testi nella lingua scelta e ricostruisce gli elenchi che dipendono da
     * essa (fusi orari e voce "automatica" delle tastiere), mantenendo le scelte correnti.
     */
    private void refreshTexts() {
        Resources r = mUiContext.getResources();
        getWindow().getDecorView().setLayoutDirection(
                TextUtils.getLayoutDirectionFromLocale(mLocale));
        setTitle(r.getString(R.string.app_name));
        mTitle.setText(r.getString(R.string.title));
        mSubtitle.setText(r.getString(R.string.subtitle));
        mLabelLanguage.setText(r.getString(R.string.label_language));
        mLabelKeyboard.setText(r.getString(R.string.label_keyboard));
        mLabelTimeZone.setText(r.getString(R.string.label_timezone));
        mHintKeyboard.setText(r.getString(R.string.keyboard_hint));
        mButtonSkip.setText(r.getString(R.string.button_skip));
        mButtonConfirm.setText(r.getString(R.string.button_confirm));

        // Tastiere: la voce "automatica" cambia testo; se l'utente non ha scelto, si segue la lingua.
        mKeyboards = KeyboardOptions.build(mLayouts, r.getString(R.string.keyboard_auto));
        boolean keepKeyboard = mKeyboardTouched && mKeyboardPos >= 0
                && mKeyboardPos < mKeyboards.size();
        int keyboardPos = keepKeyboard
                ? mKeyboardPos : KeyboardOptions.indexOfBest(mKeyboards, mLocale);
        mKeyboardPos = keyboardPos;
        mSpinnerKeyboard.setAdapter(new ArrayAdapter<>(this,
                android.R.layout.simple_spinner_dropdown_item, mKeyboards));
        mSpinnerKeyboard.setSelection(keyboardPos, false);

        // Fusi orari: nomi nella lingua scelta; se l'utente non ha scelto, si segue il paese.
        if (!mZoneTouched) {
            mZoneId = mLocaleChangedByUser
                    ? TimeZoneOptions.defaultZoneForCountry(mLocale.getCountry())
                    : TimeZoneOptions.UTC;
        }
        mZones = TimeZoneOptions.load(mLocale, r.getString(R.string.timezone_utc));
        mZonePos = TimeZoneOptions.indexOf(mZones, mZoneId);
        mZoneId = mZones.get(mZonePos).id;
        mSpinnerTimeZone.setAdapter(new ArrayAdapter<>(this,
                android.R.layout.simple_spinner_dropdown_item, mZones));
        mSpinnerTimeZone.setSelection(mZonePos, false);
    }

    private void onLanguageChanged() {
        mLocaleChangedByUser = true;
        updateUiContext();
        refreshTexts();
    }

    /** Limita la larghezza della scheda: tutta la larghezza sugli schermi piccoli. */
    private void applyFormWidth() {
        if (mForm == null) {
            return; // attivita' chiusa subito in onCreate (dispositivo gia' configurato)
        }
        DisplayMetrics dm = getResources().getDisplayMetrics();
        int gutter = getResources().getDimensionPixelSize(R.dimen.screen_padding);
        int max = getResources().getDimensionPixelSize(R.dimen.form_max_width);
        int available = dm.widthPixels - 2 * gutter;
        ViewGroup.LayoutParams lp = mForm.getLayoutParams();
        lp.width = Math.min(max, available);
        mForm.setLayoutParams(lp);
    }

    // ---- Azioni ----

    private void confirm() {
        if (mApplying || mForm == null) {
            return;
        }
        final Locale locale = mLocale;
        final String zone = mZoneId;
        final String layout = mKeyboards.get(mKeyboardPos).descriptor();
        runApply(() -> Applier.apply(getApplicationContext(), locale, zone, layout));
    }

    private void skip() {
        if (mApplying) {
            return;
        }
        runApply(() -> Applier.skip(getApplicationContext()));
    }

    /** Esegue l'applicazione fuori dal thread dell'interfaccia, poi lascia il posto alla home. */
    private void runApply(java.util.function.IntSupplier job) {
        mApplying = true;
        mButtonConfirm.setEnabled(false);
        mButtonSkip.setEnabled(false);
        mSpinnerLanguage.setEnabled(false);
        mSpinnerKeyboard.setEnabled(false);
        mSpinnerTimeZone.setEnabled(false);
        mButtonConfirm.setText(mUiContext.getResources().getString(R.string.applying));
        new Thread(() -> {
            int failures = 0;
            try {
                failures = job.getAsInt();
            } catch (RuntimeException e) {
                Log.e(TAG, "Applicazione fallita", e);
                failures = 1;
            }
            if (failures > 0) {
                Log.w(TAG, "Passi falliti: " + failures + " (si prosegue comunque)");
            }
            runOnUiThread(this::disableSelfAndFinish);
        }, "PrimoAvvio-apply").start();
    }

    /** Come Provision: toglie questa attività dal gestore dei pacchetti e chiude. */
    private void disableSelfAndFinish() {
        PackageManager pm = getPackageManager();
        ComponentName name = new ComponentName(this, PrimoAvvioActivity.class);
        Log.i(TAG, "Mi disattivo (" + name + ")");
        pm.setComponentEnabledSetting(name, PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP);
        finish();
    }

    /** Callback dei Spinner senza il metodo "niente selezionato". */
    private abstract static class Selected implements AdapterView.OnItemSelectedListener {
        abstract void onChanged(int position);

        @Override
        public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
            onChanged(position);
        }

        @Override
        public void onNothingSelected(AdapterView<?> parent) {
        }
    }
}
