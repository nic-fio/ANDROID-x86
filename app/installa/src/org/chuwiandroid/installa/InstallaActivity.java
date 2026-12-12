package org.chuwiandroid.installa;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.os.SystemProperties;
import android.text.SpannableStringBuilder;
import android.text.Spanned;
import android.text.style.RelativeSizeSpan;
import android.text.style.StyleSpan;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * App "AOSP INSTALLER" (R-I4). Una sola schermata, quattro momenti: elenco dei dischi, avviso "tutto il contenuto verra'
 * cancellato" con seconda conferma (dialogo con "Ho capito"), avanzamento, esito (con pulsante Riavvia).
 *
 * L'app NON scrive sui dischi e non ne decide l'idoneita': chiede al motore chuwi-installa tramite il ponte
 * (chuwi-installa-ponte, avviato da init in un dominio SELinux dedicato, app/installa/init.installa.rc) scrivendo le proprieta'
 * di sistema sys.chuwi.installa.{disco,elenca,installa}, e legge l'uscita del motore da /data/chuwi-installa/{elenca,installa}.txt
 * ("ID <id>", le righe del motore, "FINE <codice>"). Interfaccia del motore: righe "DISCO <nome> <byte> <tipo> <modello>",
 * "ESCLUSO <nome> <motivo>" (di questi si legge solo "troppo-piccolo:<byte necessari>", mostrato come disco non scegliibile), "ELENCO: SI|NO (motivo)"; "FASE <parola>", "AVANZAMENTO <0-100>", "ESITO: SI|NO (motivo)".
 * Righe di riscontro nel logcat con l'etichetta ChuwiInstalla (usate da app/installa/prova-installa-app.sh).
 */
public class InstallaActivity extends Activity {
    static final String TAG = "ChuwiInstalla";
    private static final String PROP_DISCO = "sys.chuwi.installa.disco";
    private static final String PROP_ELENCA = "sys.chuwi.installa.elenca";
    private static final String PROP_INSTALLA = "sys.chuwi.installa.installa";
    private static final String CARTELLA = "/data/chuwi-installa/";
    private static final long ATTESA_RISPOSTA_MS = 30000;   // dalla richiesta alla prima riga "ID" del ponte
    private static final long ATTESA_SILENZIO_MS = 150000;  // nessuna riga nuova durante l'installazione
    private static final int GRIGIO = 0xFF202124;
    private static final int ROSSO = 0xFFB3261E;
    private static final int VERDE = 0xFF1B6E2B;

    /** True solo se il sistema e' partito dalla live (androidboot.chuwi_live=1 -> ro.boot.chuwi_live, messa dal menu di avvio). */
    static boolean inLive() {
        return "1".equals(SystemProperties.get("ro.boot.chuwi_live", ""));
    }

    private enum Fase { ELENCO_ATTESA, ELENCO, AVVISO, INSTALLAZIONE, FINITO, ERRORE, NON_LIVE }

    private static final class Disco {
        String nome, tipo, modello;
        long byteTot;

        String etichetta() {
            return modello.isEmpty() ? nome : modello;
        }
    }

    private final Handler ui = new Handler(Looper.getMainLooper());
    private LinearLayout contenuto;
    private Fase fase = Fase.ELENCO_ATTESA;
    private final List<Disco> dischi = new ArrayList<>();
    private final List<Disco> troppoPiccoli = new ArrayList<>(); // esclusi per dimensione: byteTot = byte necessari
    private Disco scelto;
    private String motivoErrore = "";
    private String faseMotore = "";
    private int percentuale;
    private long idRichiesta;
    private volatile Thread sondaggio;
    private AlertDialog dialogo;
    private OnBackInvokedCallback indietro;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        ScrollView scorri = new ScrollView(this);
        scorri.setFitsSystemWindows(true);
        scorri.setFillViewport(true);
        contenuto = new LinearLayout(this);
        contenuto.setOrientation(LinearLayout.VERTICAL);
        scorri.addView(contenuto);
        setContentView(scorri);
        indietro = () -> {
            if (fase == Fase.AVVISO) mostra(Fase.ELENCO);
            else if (fase != Fase.INSTALLAZIONE) finish();
        };
        getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, indietro);
        if (!inLive()) {
            mostra(Fase.NON_LIVE);
            return;
        }
        if (!riprendi()) cercaDischi();
    }

    @Override
    protected void onDestroy() {
        ferma();
        if (dialogo != null) dialogo.dismiss();
        if (indietro != null) getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(indietro);
        super.onDestroy();
    }

    @Override
    public void onConfigurationChanged(Configuration c) {
        super.onConfigurationChanged(c);
        // Cambio di lingua (o altro) con l'app aperta: lo stato sta nei campi dell'attivita' (fase, disco scelto,
        // avanzamento), quindi basta ridisegnare la fase corrente rileggendo tutte le stringhe; l'installazione
        // in corso (sondaggio) non si tocca. Il dialogo di conferma, se aperto, si riapre nella lingua nuova.
        boolean riapri = dialogo != null && dialogo.isShowing();
        if (riapri) dialogo.dismiss();
        mostra(fase);
        if (riapri && fase == Fase.AVVISO) chiediConferma();
    }

    // ----------------------------------------------------------------------------------------------------------
    // Richieste al ponte e lettura dell'uscita del motore
    // ----------------------------------------------------------------------------------------------------------
    private void ferma() {
        Thread t = sondaggio;
        sondaggio = null;
        if (t != null) t.interrupt();
    }

    private static List<String> leggiRighe(String nome) {
        List<String> r = new ArrayList<>();
        try (BufferedReader br = new BufferedReader(new FileReader(CARTELLA + nome))) {
            String s;
            while ((s = br.readLine()) != null) r.add(s);
        } catch (IOException e) {
            return null; // file assente o non ancora leggibile
        }
        return r;
    }

    private static long idDelFile(List<String> righe) {
        if (righe == null || righe.isEmpty() || !righe.get(0).startsWith("ID ")) return -1;
        try {
            return Long.parseLong(righe.get(0).substring(3).trim());
        } catch (NumberFormatException e) {
            return -1;
        }
    }

    private static boolean finito(List<String> righe) {
        for (String s : righe) if (s.startsWith("FINE ")) return true;
        return false;
    }

    private void cercaDischi() {
        ferma();
        dischi.clear();
        mostra(Fase.ELENCO_ATTESA);
        idRichiesta = System.currentTimeMillis();
        Log.i(TAG, "RICHIESTA ELENCA " + idRichiesta);
        try {
            SystemProperties.set(PROP_ELENCA, Long.toString(idRichiesta));
        } catch (RuntimeException e) {
            Log.e(TAG, "ELENCO NO proprieta' rifiutata: " + e);
            errore(getString(R.string.error_unknown));
            return;
        }
        final long id = idRichiesta;
        avviaSondaggio(() -> {
            long inizio = SystemClock.elapsedRealtime();
            while (!Thread.currentThread().isInterrupted()) {
                List<String> r = leggiRighe("elenca.txt");
                if (idDelFile(r) == id && finito(r)) {
                    final List<String> copia = r;
                    ui.post(() -> elencoPronto(copia));
                    return;
                }
                if (SystemClock.elapsedRealtime() - inizio > ATTESA_RISPOSTA_MS + 120000) {
                    ui.post(() -> errore(getString(R.string.error_no_answer)));
                    return;
                }
                if (!pausa(500)) return;
            }
        });
    }

    private void elencoPronto(List<String> righe) {
        dischi.clear();
        troppoPiccoli.clear();
        for (String s : righe) {
            if (s.startsWith("ESCLUSO ")) {
                // ESCLUSO <nome> troppo-piccolo:<byte necessari>; gli altri motivi (sorgente, montato, ...) non si mostrano
                String[] e = s.split(" ");
                if (e.length >= 3 && e[2].startsWith("troppo-piccolo:")) {
                    Disco d = new Disco();
                    d.nome = e[1];
                    d.tipo = "";
                    d.modello = "";
                    try {
                        d.byteTot = Long.parseLong(e[2].substring("troppo-piccolo:".length()));
                        troppoPiccoli.add(d);
                    } catch (NumberFormatException ex) {
                        Log.e(TAG, "ESCLUSO illeggibile: " + s);
                    }
                }
                continue;
            }
            if (!s.startsWith("DISCO ")) continue;
            // DISCO <nome> <byte> <tipo> <modello fino a fine riga>
            String[] p = s.split(" ", 5);
            if (p.length < 4) continue;
            Disco d = new Disco();
            d.nome = p[1];
            d.tipo = p[3];
            d.modello = p.length > 4 ? p[4].trim() : "";
            try {
                d.byteTot = Long.parseLong(p[2]);
            } catch (NumberFormatException e) {
                continue;
            }
            dischi.add(d);
        }
        Log.i(TAG, "ELENCO " + dischi.size() + " dischi, " + troppoPiccoli.size() + " troppo piccoli");
        for (Disco d : troppoPiccoli) Log.i(TAG, "TROPPO PICCOLO " + d.nome + " servono " + gbSu(d.byteTot) + " GB");
        for (Disco d : dischi) Log.i(TAG, "DISCO " + d.nome + " " + d.tipo + " " + d.etichetta());
        mostra(Fase.ELENCO);
    }

    private void avviaInstallazione() {
        ferma();
        percentuale = 0;
        faseMotore = "";
        idRichiesta = System.currentTimeMillis();
        Log.i(TAG, "RICHIESTA INSTALLA " + scelto.nome + " " + idRichiesta);
        try {
            SystemProperties.set(PROP_DISCO, scelto.nome); // prima del disco, poi la richiesta: init legge entrambe
            SystemProperties.set(PROP_INSTALLA, Long.toString(idRichiesta));
        } catch (RuntimeException e) {
            Log.e(TAG, "ESITO NO proprieta' rifiutata: " + e);
            errore(getString(R.string.error_unknown));
            return;
        }
        mostra(Fase.INSTALLAZIONE);
        seguiInstallazione(idRichiesta);
    }

    /** Segue installa.txt per la richiesta indicata (id < 0: la prima che si trova, per la ripresa dopo la chiusura dell'app). */
    private void seguiInstallazione(final long id) {
        avviaSondaggio(() -> {
            long inizio = SystemClock.elapsedRealtime();
            long ultimaNovita = inizio;
            int viste = -1;
            while (!Thread.currentThread().isInterrupted()) {
                List<String> r = leggiRighe("installa.txt");
                long fileId = idDelFile(r);
                if (r != null && fileId >= 0 && (id < 0 || fileId == id)) {
                    if (r.size() != viste) {
                        viste = r.size();
                        ultimaNovita = SystemClock.elapsedRealtime();
                    }
                    final String f = ultimaFase(r);
                    final int pc = ultimaPercentuale(r);
                    final String esito = esito(r);
                    final boolean fine = finito(r);
                    ui.post(() -> avanzamento(f, pc));
                    if (esito != null || fine) {
                        ui.post(() -> concludi(esito));
                        return;
                    }
                } else if (SystemClock.elapsedRealtime() - inizio > ATTESA_RISPOSTA_MS) {
                    ui.post(() -> errore(getString(R.string.error_no_answer)));
                    return;
                }
                if (r != null && SystemClock.elapsedRealtime() - ultimaNovita > ATTESA_SILENZIO_MS) {
                    ui.post(() -> errore(getString(R.string.error_no_answer)));
                    return;
                }
                if (!pausa(500)) return;
            }
        });
    }

    /** Se c'e' un'installazione cominciata (app chiusa e riaperta, o terminata con successo) la riprende. */
    private boolean riprendi() {
        List<String> r = leggiRighe("installa.txt");
        if (r == null || idDelFile(r) < 0) return false;
        String esito = esito(r);
        boolean fine = finito(r);
        if (fine && !(esito != null && esito.startsWith("SI"))) return false; // un insuccesso passato non si ripropone
        Log.i(TAG, "RIPRESA installazione " + idDelFile(r));
        scelto = new Disco();
        scelto.nome = "";
        scelto.modello = "";
        if (esito != null && esito.startsWith("SI")) {
            percentuale = 100;
            mostra(Fase.FINITO);
        } else {
            mostra(Fase.INSTALLAZIONE);
            seguiInstallazione(-1);
        }
        return true;
    }

    private static String ultimaFase(List<String> r) {
        String f = "";
        for (String s : r) if (s.startsWith("FASE ")) f = s.substring(5).trim();
        return f;
    }

    private static int ultimaPercentuale(List<String> r) {
        int pc = 0;
        for (String s : r) {
            if (!s.startsWith("AVANZAMENTO ")) continue;
            try {
                pc = Math.max(0, Math.min(100, Integer.parseInt(s.substring(12).trim())));
            } catch (NumberFormatException e) {
                // riga illeggibile: si tiene il valore precedente
            }
        }
        return pc;
    }

    /** "SI" o "NO (motivo)" dell'ultima riga ESITO, oppure null. */
    private static String esito(List<String> r) {
        String e = null;
        for (String s : r) if (s.startsWith("ESITO: ")) e = s.substring(7).trim();
        return e;
    }

    private void avanzamento(String f, int pc) {
        if (fase != Fase.INSTALLAZIONE) return;
        if (pc != percentuale || !f.equals(faseMotore)) Log.i(TAG, "AVANZAMENTO " + (f.isEmpty() ? "-" : f) + " " + pc);
        faseMotore = f;
        percentuale = pc;
        disegna();
    }

    private void concludi(String esito) {
        if (esito != null && esito.startsWith("SI")) {
            Log.i(TAG, "ESITO SI");
            percentuale = 100;
            mostra(Fase.FINITO);
        } else {
            String motivo = esito == null ? getString(R.string.error_unknown) : esito.replaceFirst("^NO\\s*\\(?", "").replaceFirst("\\)\\s*$", "");
            if (motivo.isEmpty()) motivo = getString(R.string.error_unknown);
            Log.i(TAG, "ESITO NO " + motivo);
            errore(motivo);
        }
    }

    private void errore(String motivo) {
        ferma();
        motivoErrore = motivo;
        mostra(Fase.ERRORE);
    }

    private void avviaSondaggio(Runnable r) {
        Thread t = new Thread(r, "installa-sondaggio");
        sondaggio = t;
        t.start();
    }

    private static boolean pausa(long ms) {
        try {
            Thread.sleep(ms);
            return true;
        } catch (InterruptedException e) {
            return false;
        }
    }

    private void riavvia() {
        Log.i(TAG, "RIAVVIO richiesto");
        try {
            ((PowerManager) getSystemService(Context.POWER_SERVICE)).reboot(null);
        } catch (RuntimeException e) {
            Log.e(TAG, "RIAVVIO NO " + e);
            Toast.makeText(this, R.string.restart_failed, Toast.LENGTH_LONG).show();
        }
    }

    // ----------------------------------------------------------------------------------------------------------
    // Interfaccia (costruita in codice, come le altre app del progetto)
    // ----------------------------------------------------------------------------------------------------------
    private void mostra(Fase nuova) {
        fase = nuova;
        if (nuova == Fase.INSTALLAZIONE) {
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        } else {
            getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        }
        disegna();
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private TextView testo(CharSequence s, int sp, boolean grassetto, int colore) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(colore);
        if (grassetto) t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(0, dp(6), 0, dp(6));
        return t;
    }

    private Button pulsante(CharSequence s, int colore, View.OnClickListener l) {
        Button p = new Button(this);
        p.setText(s);
        p.setAllCaps(false);
        p.setTextSize(20);
        p.setMinHeight(dp(64));
        p.setOnClickListener(l);
        if (colore != 0) {
            GradientDrawable g = new GradientDrawable();
            g.setColor(colore);
            g.setCornerRadius(dp(8));
            p.setBackground(g);
            p.setTextColor(0xFFFFFFFF);
        }
        return p;
    }

    private LinearLayout.LayoutParams larghezzaTutta() {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(10);
        return lp;
    }

    private void disegna() {
        contenuto.removeAllViews();
        // colonna centrata, larga al massimo 720 dp: sul tablet orizzontale non si allunga su tutto lo schermo
        int larghezza = getResources().getDisplayMetrics().widthPixels;
        int massimo = dp(720);
        LinearLayout colonna = new LinearLayout(this);
        colonna.setOrientation(LinearLayout.VERTICAL);
        colonna.setPadding(dp(24), dp(20), dp(24), dp(28));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(Math.min(larghezza, massimo),
                LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.gravity = Gravity.CENTER_HORIZONTAL;
        contenuto.addView(colonna, lp);
        contenuto.setGravity(Gravity.CENTER_HORIZONTAL);

        colonna.addView(testo(getString(R.string.app_name), 28, true, GRIGIO));
        switch (fase) {
            case NON_LIVE:
                colonna.addView(testo(getString(R.string.not_live), 18, false, ROSSO));
                break;
            case ELENCO_ATTESA:
                colonna.addView(testo(getString(R.string.intro), 16, false, GRIGIO));
                colonna.addView(testo(getString(R.string.loading), 18, true, GRIGIO));
                ProgressBar giro = new ProgressBar(this);
                giro.setIndeterminate(true);
                colonna.addView(giro, larghezzaTutta());
                break;
            case ELENCO:
                disegnaElenco(colonna);
                break;
            case AVVISO:
                disegnaAvviso(colonna);
                break;
            case INSTALLAZIONE:
                disegnaAvanzamento(colonna);
                break;
            case FINITO:
                colonna.addView(testo(getString(R.string.done_title), 22, true, VERDE));
                colonna.addView(testo(getString(R.string.done_text), 20, false, GRIGIO));
                colonna.addView(pulsante(getString(R.string.restart), VERDE, v -> riavvia()), larghezzaTutta());
                break;
            case ERRORE:
                colonna.addView(testo(getString(R.string.error_title), 22, true, ROSSO));
                colonna.addView(testo(getString(R.string.error_text, motivoErrore), 18, false, GRIGIO));
                colonna.addView(pulsante(getString(R.string.to_disks), 0, v -> cercaDischi()), larghezzaTutta());
                break;
        }
    }

    private void disegnaElenco(LinearLayout colonna) {
        colonna.addView(testo(getString(R.string.intro), 16, false, GRIGIO));
        if (dischi.isEmpty()) {
            colonna.addView(testo(getString(R.string.no_disks_title), 22, true, GRIGIO));
            colonna.addView(testo(getString(R.string.no_disks_text), 17, false, GRIGIO));
            aggiungiTroppoPiccoli(colonna);
            colonna.addView(pulsante(getString(R.string.search_again), 0, v -> cercaDischi()), larghezzaTutta());
            return;
        }
        colonna.addView(testo(getString(R.string.disks_title), 22, true, GRIGIO));
        for (final Disco d : dischi) {
            SpannableStringBuilder sb = new SpannableStringBuilder();
            String nome = d.modello.isEmpty() ? getString(R.string.unnamed_disk, d.nome) : d.modello;
            sb.append(nome);
            sb.setSpan(new StyleSpan(Typeface.BOLD), 0, nome.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            String info = "\n" + getString(R.string.disk_info, gb(d.byteTot), nomeTipo(d.tipo));
            int da = sb.length();
            sb.append(info);
            sb.setSpan(new RelativeSizeSpan(0.85f), da, sb.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            Button p = pulsante(sb, 0, v -> {
                scelto = d;
                Log.i(TAG, "SCELTO " + d.nome);
                mostra(Fase.AVVISO);
            });
            p.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
            p.setMinHeight(dp(80));
            colonna.addView(p, larghezzaTutta());
        }
        aggiungiTroppoPiccoli(colonna);
        colonna.addView(pulsante(getString(R.string.search_again), 0, v -> cercaDischi()), larghezzaTutta());
    }

    /** I dischi esclusi solo per la dimensione restano in vista, con lo spazio che servirebbe (non si possono scegliere). */
    private void aggiungiTroppoPiccoli(LinearLayout colonna) {
        for (Disco d : troppoPiccoli) {
            colonna.addView(testo(getString(R.string.too_small, d.nome, gbSu(d.byteTot)), 16, false, ROSSO));
        }
    }

    private void disegnaAvviso(LinearLayout colonna) {
        colonna.addView(testo(getString(R.string.warn_title), 22, true, GRIGIO));
        TextView rosso = testo(getString(R.string.warn_erase, scelto.etichetta()), 22, true, 0xFFFFFFFF);
        GradientDrawable g = new GradientDrawable();
        g.setColor(ROSSO);
        g.setCornerRadius(dp(8));
        rosso.setBackground(g);
        rosso.setPadding(dp(16), dp(16), dp(16), dp(16));
        colonna.addView(rosso, larghezzaTutta());
        colonna.addView(testo(getString(R.string.warn_detail), 17, false, GRIGIO));
        colonna.addView(pulsante(getString(R.string.continue_), ROSSO, v -> chiediConferma()), larghezzaTutta());
        colonna.addView(pulsante(getString(R.string.back), 0, v -> mostra(Fase.ELENCO)), larghezzaTutta());
    }

    private void chiediConferma() {
        LinearLayout v = new LinearLayout(this);
        v.setOrientation(LinearLayout.VERTICAL);
        v.setPadding(dp(24), dp(12), dp(24), dp(0));
        v.addView(testo(getString(R.string.confirm_text, scelto.etichetta(), gb(scelto.byteTot)), 18, false, GRIGIO));
        final CheckBox casella = new CheckBox(this);
        casella.setText(R.string.confirm_check);
        casella.setTextSize(20);
        casella.setMinHeight(dp(56));
        v.addView(casella);
        AlertDialog d = new AlertDialog.Builder(this)
                .setTitle(R.string.confirm_title)
                .setView(v)
                .setNegativeButton(R.string.cancel, null)
                .setPositiveButton(R.string.confirm_ok, (di, w) -> avviaInstallazione())
                .create();
        dialogo = d;
        d.show();
        final Button ok = d.getButton(AlertDialog.BUTTON_POSITIVE);
        ok.setEnabled(false);
        ok.setTextColor(ROSSO);
        casella.setOnCheckedChangeListener((c, spuntata) -> ok.setEnabled(spuntata));
    }

    private void disegnaAvanzamento(LinearLayout colonna) {
        colonna.addView(testo(getString(R.string.installing_title), 22, true, GRIGIO));
        colonna.addView(testo(nomeFase(faseMotore), 20, false, GRIGIO));
        ProgressBar barra = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        barra.setMax(100);
        barra.setProgress(percentuale);
        colonna.addView(barra, larghezzaTutta());
        colonna.addView(testo(percentuale + " %", 20, true, GRIGIO));
        colonna.addView(testo(getString(R.string.installing_hint), 16, false, ROSSO));
    }

    // ----------------------------------------------------------------------------------------------------------
    // Testi
    // ----------------------------------------------------------------------------------------------------------
    private static String gb(long byteTot) {
        double g = byteTot / 1e9;
        return g < 100 ? String.format(Locale.getDefault(), "%.1f", g) : String.format(Locale.getDefault(), "%.0f", g);
    }

    /** GB (decimali, come la versione a testo) arrotondati per eccesso: "servono almeno N GB". */
    private static long gbSu(long byteTot) {
        return (byteTot + 999999999L) / 1000000000L;
    }

    private String nomeTipo(String tipo) {
        switch (tipo) {
            case "emmc": return getString(R.string.type_emmc);
            case "nvme": return getString(R.string.type_nvme);
            case "usb": return getString(R.string.type_usb);
            case "sata": return getString(R.string.type_sata);
            default: return getString(R.string.type_other);
        }
    }

    /** Parola di FASE del motore -> testo tradotto; una parola che non conosciamo si mostra com'e'. */
    private String nomeFase(String f) {
        String k = f.toLowerCase(Locale.ROOT);
        if (k.isEmpty()) return getString(R.string.phase_start);
        if (k.startsWith("prepar")) return getString(R.string.phase_prepare);
        if (k.startsWith("partiz") || k.startsWith("tabella") || k.startsWith("gpt")) return getString(R.string.phase_partitions);
        if (k.startsWith("copi")) return getString(R.string.phase_copy);
        if (k.startsWith("verific") || k.startsWith("controll")) return getString(R.string.phase_verify);
        if (k.startsWith("avvio") || k.startsWith("boot") || k.startsWith("config")) return getString(R.string.phase_boot);
        return f;
    }
}
