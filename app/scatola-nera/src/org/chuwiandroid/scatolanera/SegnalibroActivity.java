package org.chuwiandroid.scatolanera;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.media.AudioFormat;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.WindowManager;
import android.widget.TextView;
import android.widget.Toast;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.RandomAccessFile;

/**
 * Segnalibro della scatola nera (binario S). Al tocco del riquadro:
 * 1. scrive nel logcat "SEGNALIBRO n INIZIO" (etichetta ChuwiSegnalibro): il servizio della scatola nera
 *    (vendor, chuwi-scatola-nera.sh) lo legge e crea la cartella segnalibro-n sulla partizione chuwi-log;
 * 2. avviso "Segnalibro n: parla ora (1/3)" e 10 s di AudioRecord (sorgente MIC, 48 kHz, stereo se l'HAL lo
 *    accetta, altrimenti mono: si registra quello che si e' aperto) in un WAV nella cartella dell'app;
 * 3. avviso "parla ora (2/3)" e altri 10 s come fanno i browser nelle chiamate: AudioManager in
 *    MODE_IN_COMMUNICATION (ripristinato dopo) e sorgente VOICE_COMMUNICATION, che fa agganciare da Android
 *    gli effetti di elaborazione della voce (se l'immagine li ha); secondo WAV;
 * 4. scrive "SEGNALIBRO n FASE2 file=<WAV> comunicazione=<WAV>": il servizio registra 10 s direttamente dal
 *    dispositivo (tinycap), copia i WAV dell'app e fa una fotografia completa. Intanto l'app avvisa
 *    "parla ora (3/3)".
 * Con lo stesso numero n e lo stesso tipo di riga nessuna riga fa effetto due volte (il servizio le ricorda):
 * per questo le righe della seconda registrazione dell'app hanno tipi propri (APPCOM, MODOCOM, STATCOM, ERRORECOM).
 */
public class SegnalibroActivity extends Activity {
    static final String TAG = "ChuwiSegnalibro";
    private static final int RATE = 48000;
    private static final int SECONDI = 10;
    private static final int RICHIESTA_PERMESSO = 1;
    private static final int TENUTI = 3; // WAV dell'app tenuti nella cartella (RAM sulla live)

    private final Handler ui = new Handler(Looper.getMainLooper());
    private TextView testo;
    // statici: una ricreazione dell'attivita' (rotazione, ecc.) non deve far partire un secondo segnalibro
    private static volatile boolean inCorso;
    private static volatile int numero;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        testo = new TextView(this);
        testo.setTextSize(34);
        testo.setGravity(Gravity.CENTER);
        testo.setPadding(48, 48, 48, 48);
        testo.setFitsSystemWindows(true);
        setContentView(testo);
        if (b == null) avvia();
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        avvia();
    }

    private void avvia() {
        if (inCorso) {
            mostra("Segnalibro " + numero + " ancora in corso", false);
            return;
        }
        inCorso = true;
        SharedPreferences p = getSharedPreferences("segnalibro", MODE_PRIVATE);
        numero = p.getInt("n", 0) + 1;
        p.edit().putInt("n", numero).apply();
        final int n = numero;
        Log.i(TAG, "SEGNALIBRO " + n + " INIZIO");
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            nuovoLavoro(n);
        } else {
            // Non dovrebbe succedere (concesso per predefinito): si chiede, e senza permesso si salta la fase 1.
            requestPermissions(new String[] {Manifest.permission.RECORD_AUDIO}, RICHIESTA_PERMESSO);
        }
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] permessi, int[] esiti) {
        if (code != RICHIESTA_PERMESSO) return;
        final int n = numero;
        if (esiti.length == 0 || esiti[0] != PackageManager.PERMISSION_GRANTED) {
            Log.i(TAG, "SEGNALIBRO " + n + " ERRORE permesso del microfono negato");
            nuovoLavoro(n, false);
        } else {
            nuovoLavoro(n);
        }
    }

    private void nuovoLavoro(final int n) {
        nuovoLavoro(n, true);
    }

    private void nuovoLavoro(final int n, final boolean conMicrofono) {
        new Thread(() -> lavoro(n, conMicrofono), "segnalibro-" + n).start();
    }

    private void mostra(final String s, final boolean toast) {
        ui.post(() -> {
            testo.setText(s);
            if (toast) Toast.makeText(getApplicationContext(), s, Toast.LENGTH_LONG).show();
        });
    }

    private void lavoro(int n, boolean conMicrofono) {
        mostra("Segnalibro " + n + ": parla ora (1/3)", true);
        String file = null;
        String fileCom = null;
        if (conMicrofono) {
            try {
                file = registra(n, MediaRecorder.AudioSource.MIC, "app", "", false);
            } catch (Throwable t) {
                Log.i(TAG, "SEGNALIBRO " + n + " ERRORE registrazione: " + t);
            }
            mostra("Segnalibro " + n + ": parla ora (2/3)", true);
            try {
                fileCom = registra(n, MediaRecorder.AudioSource.VOICE_COMMUNICATION, "comunicazione", "COM", true);
            } catch (Throwable t) {
                Log.i(TAG, "SEGNALIBRO " + n + " ERRORECOM registrazione: " + t);
            }
        }
        // La riga FASE2 parte appena i WAV sono chiusi: il servizio comincia subito la sua registrazione.
        Log.i(TAG, "SEGNALIBRO " + n + " FASE2" + (file != null ? " file=" + file : "")
                + (fileCom != null ? " comunicazione=" + fileCom : ""));
        mostra("Segnalibro " + n + ": parla ora (3/3)", true);
        try {
            Thread.sleep((SECONDI + 2) * 1000L);
        } catch (InterruptedException e) {
            // niente
        }
        Log.i(TAG, "SEGNALIBRO " + n + " FINE");
        mostra("Segnalibro " + n + ": fatto", true);
        try {
            Thread.sleep(2500);
        } catch (InterruptedException e) {
            // niente
        }
        inCorso = false;
        ui.post(this::finish);
    }

    /**
     * Registra SECONDI secondi dall'HAL con la sorgente data; ritorna il percorso del WAV (o null se non si e'
     * registrato nulla). "suffisso" dà il nome del WAV (segnalibro-n-suffisso.wav), "com" il prefisso dei tipi di riga
     * del registro (vedi sopra). Con "comunicazione" l'AudioManager passa a MODE_IN_COMMUNICATION per la durata della
     * registrazione e poi torna al modo di prima (come fanno i browser).
     */
    private String registra(int n, int sorgente, String suffisso, String com, boolean comunicazione) throws IOException {
        AudioManager am = getSystemService(AudioManager.class);
        int modoPrima = am.getMode();
        if (comunicazione) {
            try {
                am.setMode(AudioManager.MODE_IN_COMMUNICATION);
            } catch (Throwable t) {
                Log.i(TAG, "SEGNALIBRO " + n + " MODOCOM setMode non riuscito: " + t);
            }
            Log.i(TAG, "SEGNALIBRO " + n + " MODOCOM modo audio=" + am.getMode() + " (prima " + modoPrima + ")");
        }
        try {
            return registraSorgente(n, sorgente, suffisso, com);
        } finally {
            if (comunicazione) am.setMode(modoPrima);
        }
    }

    private String registraSorgente(int n, int sorgente, String suffisso, String com) throws IOException {
        int[] canaliProve = {AudioFormat.CHANNEL_IN_STEREO, AudioFormat.CHANNEL_IN_MONO};
        AudioRecord rec = null;
        int canali = 0;
        for (int mask : canaliProve) {
            int min = AudioRecord.getMinBufferSize(RATE, mask, AudioFormat.ENCODING_PCM_16BIT);
            int ch = mask == AudioFormat.CHANNEL_IN_STEREO ? 2 : 1;
            if (min <= 0) {
                Log.i(TAG, "SEGNALIBRO " + n + " APP" + com + " formato non accettato: " + ch + " canali, " + RATE + " Hz (min=" + min + ")");
                continue;
            }
            AudioRecord r = null;
            try {
                r = new AudioRecord.Builder()
                        .setAudioSource(sorgente)
                        .setAudioFormat(new AudioFormat.Builder()
                                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                                .setSampleRate(RATE)
                                .setChannelMask(mask)
                                .build())
                        .setBufferSizeInBytes(Math.max(min * 4, RATE * ch * 2 / 5))
                        .build();
            } catch (Throwable t) {
                Log.i(TAG, "SEGNALIBRO " + n + " APP" + com + " AudioRecord non creato con " + ch + " canali: " + t);
            }
            if (r != null && r.getState() == AudioRecord.STATE_INITIALIZED) {
                rec = r;
                canali = ch;
                break;
            }
            if (r != null) r.release();
        }
        if (rec == null) {
            Log.i(TAG, "SEGNALIBRO " + n + " ERRORE" + com + " nessun AudioRecord inizializzato (stereo e mono a " + RATE + " Hz)");
            return null;
        }
        File dir = getFilesDir();
        // puliamo i WAV vecchi (segnalibro-<k>-app.wav e segnalibro-<k>-comunicazione.wav)
        File[] vecchi = dir.listFiles();
        if (vecchi != null) {
            for (File f : vecchi) {
                String nome = f.getName();
                if (nome.startsWith("segnalibro-") && nome.endsWith(".wav") && nome.indexOf('-', 11) > 0) {
                    try {
                        int k = Integer.parseInt(nome.substring(11, nome.indexOf('-', 11)));
                        if (k <= n - TENUTI) f.delete();
                    } catch (NumberFormatException e) {
                        // niente
                    }
                }
            }
        }
        File wav = new File(dir, "segnalibro-" + n + "-" + suffisso + ".wav");
        long campioniAttesi = (long) RATE * SECONDI * canali;
        long campioni = 0;
        long picco = 0;
        double somma = 0;
        long saturati = 0;
        long salti = 0;
        long blocchiVuoti = 0;
        long blocchi = 0;
        int errori = 0;
        short prec = 0;
        short[] buf = new short[RATE * canali / 20]; // blocchi da 50 ms
        long t0 = System.nanoTime();
        rec.startRecording();
        if (rec.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
            Log.i(TAG, "SEGNALIBRO " + n + " ERRORE" + com + " startRecording non ha avviato la registrazione");
            rec.release();
            return null;
        }
        AudioDeviceInfo disp = rec.getRoutedDevice();
        Log.i(TAG, "SEGNALIBRO " + n + " APP" + com + " aperto: sorgente=" + sorgente + " " + canali + " canali, " + rec.getSampleRate() + " Hz, dispositivo tipo="
                + (disp != null ? disp.getType() : -1) + " buffer=" + rec.getBufferSizeInFrames() + " frame");
        try (FileOutputStream out = new FileOutputStream(wav)) {
            out.write(new byte[44]); // intestazione, riscritta alla fine
            byte[] bytes = new byte[buf.length * 2];
            while (campioni < campioniAttesi) {
                int l = rec.read(buf, 0, Math.min(buf.length, (int) (campioniAttesi - campioni)));
                if (l <= 0) {
                    errori++;
                    if (System.nanoTime() - t0 > (SECONDI + 5) * 1_000_000_000L) break;
                    try {
                        Thread.sleep(20);
                    } catch (InterruptedException e) {
                        break;
                    }
                    continue;
                }
                boolean vuoto = true;
                for (int i = 0; i < l; i++) {
                    short s = buf[i];
                    int a = Math.abs((int) s);
                    if (a > picco) picco = a;
                    if (a >= 32760) saturati++;
                    if (a != 0) vuoto = false;
                    somma += (double) s * s;
                    if (canali == 1 || (i % canali) == 0) {
                        if (Math.abs((int) s - (int) prec) > 16000) salti++;
                        prec = s;
                    }
                    bytes[2 * i] = (byte) (s & 0xff);
                    bytes[2 * i + 1] = (byte) ((s >> 8) & 0xff);
                }
                if (vuoto) blocchiVuoti++;
                blocchi++;
                campioni += l;
                out.write(bytes, 0, l * 2);
            }
        } finally {
            rec.stop();
            rec.release();
        }
        scriviIntestazione(wav, campioni, canali, RATE);
        long ms = (System.nanoTime() - t0) / 1_000_000L;
        double rms = campioni > 0 ? Math.sqrt(somma / campioni) : 0;
        Log.i(TAG, "SEGNALIBRO " + n + " STAT" + com + " sorgente=" + sorgente + " rate=" + RATE + " canali=" + canali + " campioni=" + campioni
                + " durata_ms=" + ms + " picco=" + picco + " rms=" + (long) rms + " saturati=" + saturati
                + " salti=" + salti + " blocchi_vuoti=" + blocchiVuoti + "/" + blocchi + " errori_lettura=" + errori);
        return wav.getAbsolutePath();
    }

    private static void scriviIntestazione(File f, long campioni, int canali, int rate) throws IOException {
        long dati = campioni * 2;
        byte[] h = new byte[44];
        put(h, 0, "RIFF");
        put32(h, 4, 36 + dati);
        put(h, 8, "WAVE");
        put(h, 12, "fmt ");
        put32(h, 16, 16);
        put16(h, 20, 1); // PCM
        put16(h, 22, canali);
        put32(h, 24, rate);
        put32(h, 28, (long) rate * canali * 2);
        put16(h, 32, canali * 2);
        put16(h, 34, 16);
        put(h, 36, "data");
        put32(h, 40, dati);
        try (RandomAccessFile r = new RandomAccessFile(f, "rw")) {
            r.seek(0);
            r.write(h);
        }
    }

    private static void put(byte[] b, int o, String s) {
        for (int i = 0; i < s.length(); i++) b[o + i] = (byte) s.charAt(i);
    }

    private static void put16(byte[] b, int o, int v) {
        b[o] = (byte) (v & 0xff);
        b[o + 1] = (byte) ((v >> 8) & 0xff);
    }

    private static void put32(byte[] b, int o, long v) {
        for (int i = 0; i < 4; i++) b[o + i] = (byte) ((v >> (8 * i)) & 0xff);
    }
}
