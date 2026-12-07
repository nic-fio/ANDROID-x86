package org.chuwiandroid.diagnostica;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.os.SystemProperties;
import android.provider.MediaStore;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.FileReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/**
 * App "Diagnostica" (binario 4-G). Chiede al raccoglitore di sistema (script vendor chuwi-diagnostica.sh, avviato da init
 * quando l'app scrive la proprieta' sys.chuwi.diag.raccogli) di leggere l'hardware e lo stato del dispositivo, mostra
 * l'elenco dei componenti con l'esito (funziona / driver con errori / nessun driver / non trovato), ne fa un file zip e lo
 * salva: in Download (MediaStore), nella partizione FAT chuwi-rapporti della chiavetta di avvio (lo fa il raccoglitore,
 * sys.chuwi.diag.chiavetta), con il pulsante Condividi (ACTION_SEND) o dove sceglie l'utente (selettore di file, SAF).
 * Il raccoglitore scrive i suoi file nella cartella dei dati dell'app (rapporto/, stato, chiavetta.esito) e li rende
 * leggibili all'app. Con l'extra booleano "automatico" salva da solo (Download + chiavetta): serve alle prove.
 * Il logcat porta righe di riscontro con l'etichetta ChuwiDiagnostica (RACCOLTA..., DOWNLOAD..., CHIAVETTA..., AUTOMATICO...).
 */
public class DiagnosticaActivity extends Activity {
    static final String TAG = "ChuwiDiagnostica";
    private static final String PROP_RACCOGLI = "sys.chuwi.diag.raccogli";
    private static final String PROP_CHIAVETTA = "sys.chuwi.diag.chiavetta";
    private static final int RICHIESTA_ALTROVE = 7;
    private static final long ATTESA_RACCOLTA_MS = 180000;
    private static final long ATTESA_CHIAVETTA_MS = 90000;

    private static final String INTRODUZIONE =
            "Il rapporto contiene: modello e BIOS del dispositivo (senza numeri di serie), processore e memoria, "
            + "l'elenco dei dispositivi PCI, USB, I2C e HID con il driver agganciato o la sua mancanza, errori del kernel e dei "
            + "firmware, stato di schermo, tocco, Wi-Fi, Bluetooth, audio, fotocamere, sensori, batteria e sospensione, "
            + "e un estratto dei registri dell'avvio corrente. Non contiene nomi di reti Wi-Fi, indirizzi MAC completi, "
            + "numeri di serie né dati delle app.";

    private final Handler ui = new Handler(Looper.getMainLooper());
    private TextView testoStato;
    private TextView testoSalvataggi;
    private LinearLayout elenco;
    private Button pulsanteDiNuovo;
    private Button pulsanteSalva;
    private Button pulsanteCondividi;
    private Button pulsanteAltrove;

    private volatile boolean inCorso;
    private volatile boolean pronto;
    private volatile boolean automatico;
    private File zip;
    private String nomeBase;
    private Uri uriDownload;
    private final StringBuilder salvataggi = new StringBuilder();

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        costruisciInterfaccia();
        if (b == null) avvia(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        avvia(intent);
    }

    // ----------------------------------------------------------------------------------------------------------
    // Interfaccia (costruita in codice, come il Segnalibro: nessun layout XML)
    // ----------------------------------------------------------------------------------------------------------
    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private TextView testo(String s, int sp, boolean grassetto) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(0xFF202124);
        if (grassetto) t.setTypeface(Typeface.DEFAULT_BOLD);
        return t;
    }

    private Button pulsante(String s, View.OnClickListener l) {
        Button p = new Button(this);
        p.setText(s);
        p.setAllCaps(false);
        p.setOnClickListener(l);
        p.setEnabled(false);
        return p;
    }

    private void costruisciInterfaccia() {
        ScrollView scorri = new ScrollView(this);
        scorri.setFitsSystemWindows(true);
        LinearLayout radice = new LinearLayout(this);
        radice.setOrientation(LinearLayout.VERTICAL);
        radice.setPadding(dp(20), dp(16), dp(20), dp(24));
        scorri.addView(radice);

        radice.addView(testo("Diagnostica del dispositivo", 26, true));
        TextView intro = testo(INTRODUZIONE, 15, false);
        intro.setPadding(0, dp(8), 0, dp(12));
        radice.addView(intro);

        testoStato = testo("", 17, true);
        testoStato.setPadding(0, dp(4), 0, dp(8));
        radice.addView(testoStato);

        elenco = new LinearLayout(this);
        elenco.setOrientation(LinearLayout.VERTICAL);
        radice.addView(elenco);

        LinearLayout riga1 = new LinearLayout(this);
        riga1.setOrientation(LinearLayout.HORIZONTAL);
        riga1.setGravity(Gravity.START);
        riga1.setPadding(0, dp(16), 0, 0);
        pulsanteSalva = pulsante("Salva rapporto", v -> salva(false));
        pulsanteCondividi = pulsante("Condividi", v -> salva(true));
        pulsanteAltrove = pulsante("Salva altrove…", v -> salvaAltrove());
        pulsanteDiNuovo = pulsante("Rifai", v -> avvia(getIntent()));
        for (Button p : new Button[] {pulsanteSalva, pulsanteCondividi, pulsanteAltrove, pulsanteDiNuovo}) {
            riga1.addView(p);
        }
        radice.addView(riga1);

        testoSalvataggi = testo("", 15, false);
        testoSalvataggi.setPadding(0, dp(8), 0, 0);
        radice.addView(testoSalvataggi);
        setContentView(scorri);
    }

    private void mostraStato(final String s) {
        ui.post(() -> testoStato.setText(s));
    }

    private void aggiungiSalvataggio(final String riga) {
        synchronized (salvataggi) {
            salvataggi.append(riga).append('\n');
        }
        ui.post(() -> {
            synchronized (salvataggi) {
                testoSalvataggi.setText(salvataggi.toString().trim());
            }
        });
    }

    private void abilita(final boolean si) {
        ui.post(() -> {
            pulsanteSalva.setEnabled(si);
            pulsanteCondividi.setEnabled(si);
            pulsanteAltrove.setEnabled(si);
            pulsanteDiNuovo.setEnabled(!inCorso);
        });
    }

    private static String etichetta(String esito) {
        switch (esito) {
            case "funziona": return "FUNZIONA";
            case "errori": return "DRIVER CON ERRORI";
            case "nessun-driver": return "NESSUN DRIVER";
            case "non-trovato": return "NON TROVATO";
            default: return esito;
        }
    }

    private static int colore(String esito) {
        switch (esito) {
            case "funziona": return 0xFF2E7D32;
            case "errori": return 0xFFEF6C00;
            case "nessun-driver": return 0xFFC62828;
            default: return 0xFF616161;
        }
    }

    private void mostraElenco(List<String[]> righe) {
        elenco.removeAllViews();
        for (String[] r : righe) {
            LinearLayout voce = new LinearLayout(this);
            voce.setOrientation(LinearLayout.VERTICAL);
            voce.setPadding(0, dp(6), 0, dp(6));
            LinearLayout testa = new LinearLayout(this);
            testa.setOrientation(LinearLayout.HORIZONTAL);
            TextView titolo = testo(r[1], 18, true);
            titolo.setMinWidth(dp(260));
            TextView esito = testo(etichetta(r[2]), 15, true);
            esito.setTextColor(colore(r[2]));
            esito.setGravity(Gravity.CENTER_VERTICAL);
            testa.addView(titolo);
            testa.addView(esito);
            voce.addView(testa);
            voce.addView(testo(r[3], 14, false));
            elenco.addView(voce);
        }
    }

    // ----------------------------------------------------------------------------------------------------------
    // Raccolta
    // ----------------------------------------------------------------------------------------------------------
    private void avvia(Intent intent) {
        if (inCorso) return;
        automatico = intent != null && intent.getBooleanExtra("automatico", false);
        inCorso = true;
        pronto = false;
        uriDownload = null;
        synchronized (salvataggi) {
            salvataggi.setLength(0);
        }
        testoSalvataggi.setText("");
        elenco.removeAllViews();
        abilita(false);
        mostraStato("Raccolta in corso… (circa mezzo minuto)");
        new Thread(() -> {
            String esito;
            try {
                esito = raccogli();
            } catch (Exception e) {
                Log.w(TAG, "raccolta fallita", e);
                esito = "ERRORE " + e;
            }
            final String fine = esito;
            ui.post(() -> raccoltaFinita(fine));
        }, "diagnostica-raccolta").start();
    }

    private static void scrivi(File f, String s) throws IOException {
        try (FileOutputStream o = new FileOutputStream(f)) {
            o.write(s.getBytes(StandardCharsets.UTF_8));
        }
    }

    private static String leggi(File f) {
        try (BufferedReader r = new BufferedReader(new FileReader(f))) {
            String s = r.readLine();
            return s == null ? "" : s.trim();
        } catch (IOException e) {
            return "";
        }
    }

    private List<String[]> righe;

    private String raccogli() throws Exception {
        File dir = getFilesDir();
        File stato = new File(dir, "stato");
        String id = Long.toString(System.currentTimeMillis());
        scrivi(stato, "RICHIESTO " + id);
        new File(dir, "rapporto.zip").delete();
        Log.i(TAG, "RACCOLTA INIZIO " + id);
        try {
            SystemProperties.set(PROP_RACCOGLI, id);
        } catch (RuntimeException e) {
            return "ERRORE impossibile chiedere la raccolta al sistema: " + e.getMessage();
        }
        String atteso = "FINITO " + id;
        long limite = SystemClock.elapsedRealtime() + ATTESA_RACCOLTA_MS;
        while (!atteso.equals(leggi(stato))) {
            if (SystemClock.elapsedRealtime() > limite) {
                return "ERRORE il raccoglitore non ha risposto entro tre minuti (immagine senza raccoglitore?)";
            }
            Thread.sleep(500);
        }
        File rapporto = new File(dir, "rapporto");
        List<String[]> lette = new ArrayList<>();
        try (BufferedReader r = new BufferedReader(new FileReader(new File(rapporto, "riepilogo.txt")))) {
            String l;
            while ((l = r.readLine()) != null) {
                String[] c = l.split("\\|", 4);
                if (c.length == 4) lette.add(c);
            }
        }
        righe = lette;
        nomeBase = leggi(new File(rapporto, "nome-base.txt"));
        if (nomeBase.isEmpty()) nomeBase = "RAPPORTO-dispositivo";
        zip = new File(dir, "rapporto.zip");
        creaZip(rapporto, zip);
        Log.i(TAG, "RACCOLTA FINITA righe=" + lette.size() + " zip=" + zip.length() + " nome=" + nomeBase + ".zip");
        return "OK";
    }

    private void creaZip(File radice, File uscita) throws IOException {
        try (ZipOutputStream z = new ZipOutputStream(new FileOutputStream(uscita))) {
            aggiungi(z, radice, "");
        }
    }

    private void aggiungi(ZipOutputStream z, File cartella, String prefisso) throws IOException {
        File[] figli = cartella.listFiles();
        if (figli == null) return;
        java.util.Arrays.sort(figli);
        for (File f : figli) {
            if (f.isDirectory()) {
                aggiungi(z, f, prefisso + f.getName() + "/");
            } else if (!f.getName().equals("nome-base.txt")) {
                ZipEntry e = new ZipEntry(prefisso + f.getName());
                e.setTime(f.lastModified());
                z.putNextEntry(e);
                try (InputStream in = new FileInputStream(f)) {
                    copia(in, z);
                }
                z.closeEntry();
            }
        }
    }

    private static void copia(InputStream in, OutputStream out) throws IOException {
        byte[] buf = new byte[65536];
        int n;
        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
    }

    private void raccoltaFinita(String esito) {
        inCorso = false;
        if (!"OK".equals(esito)) {
            mostraStato(esito.startsWith("ERRORE ") ? esito.substring(7) : esito);
            testoStato.setTextColor(0xFFC62828);
            abilita(false);
            if (automatico) Log.i(TAG, "AUTOMATICO FINITO " + esito);
            return;
        }
        testoStato.setTextColor(0xFF000000);
        pronto = true;
        mostraElenco(righe);
        mostraStato("Rapporto pronto: " + nomeBase + ".zip (" + (zip.length() / 1024) + " KB). Salvalo, condividilo o mandalo per email.");
        abilita(true);
        if (automatico) {
            salva(false);
        }
    }

    // ----------------------------------------------------------------------------------------------------------
    // Salvataggi
    // ----------------------------------------------------------------------------------------------------------
    private void salva(final boolean poiCondividi) {
        if (!pronto) return;
        abilita(false);
        new Thread(() -> {
            try {
                if (uriDownload == null) {
                    String d = salvaInDownload();
                    aggiungiSalvataggio(d);
                }
                // chiavetta: solo se l'immagine la ha; il raccoglitore dice se la partizione c'e'
                if (!poiCondividi) aggiungiSalvataggio(salvaSullaChiavetta());
            } catch (Exception e) {
                Log.w(TAG, "salvataggio fallito", e);
                aggiungiSalvataggio("Salvataggio non riuscito: " + e);
            }
            if (poiCondividi && uriDownload != null) {
                final Uri u = uriDownload;
                ui.post(() -> condividi(u));
            }
            if (automatico) Log.i(TAG, "AUTOMATICO FINITO OK");
            abilita(true);
        }, "diagnostica-salva").start();
    }

    private String salvaInDownload() throws IOException {
        ContentResolver cr = getContentResolver();
        ContentValues v = new ContentValues();
        v.put(MediaStore.MediaColumns.DISPLAY_NAME, nomeBase + ".zip");
        v.put(MediaStore.MediaColumns.MIME_TYPE, "application/zip");
        v.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
        v.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri uri = cr.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, v);
        if (uri == null) throw new IOException("MediaStore non ha creato il file");
        try (InputStream in = new FileInputStream(zip); OutputStream out = cr.openOutputStream(uri)) {
            if (out == null) throw new IOException("impossibile scrivere il file in Download");
            copia(in, out);
        } catch (IOException e) {
            cr.delete(uri, null, null);
            throw e;
        }
        ContentValues fine = new ContentValues();
        fine.put(MediaStore.MediaColumns.IS_PENDING, 0);
        cr.update(uri, fine, null, null);
        uriDownload = uri;
        String nome = nomeBase + ".zip";
        try (Cursor c = cr.query(uri, new String[] {MediaStore.MediaColumns.DISPLAY_NAME}, null, null, null)) {
            if (c != null && c.moveToFirst()) nome = c.getString(0);
        } catch (RuntimeException ignorata) {
            // il nome mostrato resta quello richiesto
        }
        Log.i(TAG, "DOWNLOAD OK " + nome);
        return "Salvato in Download: " + nome;
    }

    private String salvaSullaChiavetta() throws Exception {
        File dir = getFilesDir();
        File esito = new File(dir, "chiavetta.esito");
        String id = Long.toString(System.currentTimeMillis());
        scrivi(esito, "RICHIESTO " + id);
        try {
            SystemProperties.set(PROP_CHIAVETTA, id);
        } catch (RuntimeException e) {
            return "Chiavetta: richiesta non riuscita (" + e.getMessage() + ")";
        }
        long limite = SystemClock.elapsedRealtime() + ATTESA_CHIAVETTA_MS;
        String s;
        while (true) {
            s = leggi(esito);
            if (s.startsWith("SI ") || s.startsWith("NO ")) break;
            if (SystemClock.elapsedRealtime() > limite) {
                s = "NO il raccoglitore non ha risposto";
                break;
            }
            Thread.sleep(500);
        }
        Log.i(TAG, "CHIAVETTA " + s);
        if (s.startsWith("SI ")) {
            return "Salvato sulla chiavetta (volume RAPPORTI): " + s.substring(3)
                    + ". Da Windows: attacca la chiavetta e apri il disco RAPPORTI.";
        }
        return "Chiavetta: non salvato (" + s.substring(3) + ")";
    }

    private void condividi(Uri uri) {
        Intent i = new Intent(Intent.ACTION_SEND);
        i.setType("application/zip");
        i.putExtra(Intent.EXTRA_STREAM, uri);
        i.putExtra(Intent.EXTRA_SUBJECT, nomeBase);
        i.putExtra(Intent.EXTRA_TEXT, "Rapporto di diagnostica " + nomeBase);
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        try {
            startActivity(Intent.createChooser(i, "Condividi il rapporto"));
        } catch (RuntimeException e) {
            aggiungiSalvataggio("Condividi non riuscito: " + e.getMessage());
        }
    }

    private void salvaAltrove() {
        if (!pronto) return;
        Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("application/zip");
        i.putExtra(Intent.EXTRA_TITLE, nomeBase + ".zip");
        try {
            startActivityForResult(i, RICHIESTA_ALTROVE);
        } catch (RuntimeException e) {
            aggiungiSalvataggio("Il selettore di file non e' disponibile: " + e.getMessage());
        }
    }

    @Override
    protected void onActivityResult(int code, int result, Intent dati) {
        super.onActivityResult(code, result, dati);
        if (code != RICHIESTA_ALTROVE || result != RESULT_OK || dati == null || dati.getData() == null) return;
        final Uri uri = dati.getData();
        new Thread(() -> {
            try (InputStream in = new FileInputStream(zip); OutputStream out = getContentResolver().openOutputStream(uri)) {
                if (out == null) throw new IOException("impossibile scrivere il file scelto");
                copia(in, out);
                Log.i(TAG, "ALTROVE OK");
                aggiungiSalvataggio("Salvato nel file scelto.");
            } catch (IOException e) {
                aggiungiSalvataggio("Salvataggio nel file scelto non riuscito: " + e.getMessage());
            }
        }, "diagnostica-altrove").start();
    }
}
