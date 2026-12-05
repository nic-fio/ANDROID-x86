package org.chuwiandroid.provamicrofono;

import android.app.Activity;
import android.media.AudioFormat;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.media.audiofx.AcousticEchoCanceler;
import android.media.audiofx.AutomaticGainControl;
import android.media.audiofx.NoiseSuppressor;
import android.os.Bundle;
import android.util.Log;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

/**
 * App di PROVA del microfono (non e' nell'immagine). Registra 5 secondi con AudioRecord (sorgente MIC,
 * mono, 48000 Hz, 16 bit): la strada di ogni app, da audioserver, audio policy e HAL fino ad ALSA.
 * I campioni vanno in files/registrazione.raw (PCM 16 bit little endian mono; lo legge prova-microfono.sh
 * da root) e l'esito nel registro, tag ProvaMicrofono:
 *   REGISTRATORE: stato=<n>        (1 = AudioRecord inizializzato)
 *   DISPOSITIVO: tipo=<n>          (tipo AudioDeviceInfo del dispositivo d'ingresso scelto dalla policy)
 *   LETTI: <n>                     (campioni letti; 0 o negativo = errore)
 *   FINE: ok
 * Con "--ei canali 2" nell'am start registra in stereo (diagnosi: il file e' allora interlacciato a 2 canali).
 * Parametri facoltativi dell'am start (per la prova con voce, prova-microfono-voce.sh; predefiniti = sopra):
 *   --ei sorgente <n>   sorgente di AudioRecord (1 = MIC, 7 = VOICE_COMMUNICATION)
 *   --ei modo <n>       modo di AudioManager durante la registrazione (3 = MODE_IN_COMMUNICATION; ripristinato dopo),
 *                       come fanno i browser nelle chiamate
 *   --ei secondi <n>    durata
 *   --ei attesa <n>     secondi in piu' con la registrazione aperta dopo l'ultima lettura (per guardare la catena
 *                       degli effetti con dumpsys; in QEMU l'ingresso scorre piu' in fretta del tempo reale)
 *   --ei lettura <n>    campioni per ogni read() (predefinito 4096; i browser leggono a pezzi da 10 ms, cioe' 480)
 *   --es file <nome>    nome del file in files/ (predefinito registrazione.raw)
 * Scrive sempre anche EFFETTI: aec=<0|1> ns=<0|1> agc=<0|1> (effetti di preprocessing che il sistema offre alle app)
 * e MODO: <modo corrente> (prima <modo precedente>), sorgente=<n>.
 * Richiede il permesso RECORD_AUDIO (lo concede prova-microfono.sh con "pm grant"). Parte da "am start" e si chiude da sola.
 */
public class ProvaMicrofonoActivity extends Activity {
    private static final String TAG = "ProvaMicrofono";
    private static final int FREQ_CAMPIONAMENTO = 48000;
    private static final int SECONDI_PREDEFINITI = 5;

    @Override
    protected void onCreate(Bundle stato) {
        super.onCreate(stato);
        new Thread(this::registra, "ProvaMicrofono").start();
    }

    private void registra() {
        int sorgente = getIntent().getIntExtra("sorgente", MediaRecorder.AudioSource.MIC);
        int modo = getIntent().getIntExtra("modo", -1);
        int secondi = getIntent().getIntExtra("secondi", SECONDI_PREDEFINITI);
        String nomeFile = getIntent().getStringExtra("file");
        if (nomeFile == null) nomeFile = "registrazione.raw";
        AudioManager am = getSystemService(AudioManager.class);
        int modoPrima = am.getMode();
        if (modo >= 0) am.setMode(modo);
        Log.i(TAG, "MODO: " + am.getMode() + " (prima " + modoPrima + "), sorgente=" + sorgente);
        Log.i(TAG, "EFFETTI: aec=" + (AcousticEchoCanceler.isAvailable() ? 1 : 0) + " ns=" + (NoiseSuppressor.isAvailable() ? 1 : 0)
                + " agc=" + (AutomaticGainControl.isAvailable() ? 1 : 0));
        try {
            registra(sorgente, secondi, nomeFile, getIntent().getIntExtra("attesa", 0),
                    getIntent().getIntExtra("lettura", 4096));
        } finally {
            if (modo >= 0) am.setMode(modoPrima);
        }
        Log.i(TAG, "FINE: ok");
        runOnUiThread(this::finish);
    }

    private void registra(int sorgente, int secondi, String nomeFile, int attesa, int lettura) {
        int canali = getIntent().getIntExtra("canali", 1);
        int maschera = canali == 2 ? AudioFormat.CHANNEL_IN_STEREO : AudioFormat.CHANNEL_IN_MONO;
        int minimo = AudioRecord.getMinBufferSize(FREQ_CAMPIONAMENTO, maschera, AudioFormat.ENCODING_PCM_16BIT);
        Log.i(TAG, "BUFFER MINIMO: " + minimo);
        AudioRecord r = new AudioRecord.Builder()
                .setAudioSource(sorgente)
                .setAudioFormat(new AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(FREQ_CAMPIONAMENTO)
                        .setChannelMask(maschera)
                        .build())
                .setBufferSizeInBytes(Math.max(minimo, 4096) * 4)
                .build();
        Log.i(TAG, "REGISTRATORE: stato=" + r.getState());
        int totale = 0;
        if (r.getState() == AudioRecord.STATE_INITIALIZED) {
            File f = new File(getFilesDir(), nomeFile);
            try (FileOutputStream out = new FileOutputStream(f)) {
                r.startRecording();
                Log.i(TAG, "STATO REGISTRAZIONE: " + r.getRecordingState());
                int voluti = FREQ_CAMPIONAMENTO * secondi * canali; // campioni, non fotogrammi
                short[] buf = new short[lettura];
                byte[] byt = new byte[buf.length * 2];
                long fine = System.currentTimeMillis() + (secondi + 5) * 1000L; // tetto, se la lettura si blocca
                while (totale < voluti && System.currentTimeMillis() < fine) {
                    int n = r.read(buf, 0, Math.min(buf.length, voluti - totale));
                    if (n <= 0) {
                        Log.e(TAG, "read ha dato " + n);
                        if (totale == 0) totale = n;
                        break;
                    }
                    for (int i = 0; i < n; i++) {
                        byt[2 * i] = (byte) (buf[i] & 0xff);
                        byt[2 * i + 1] = (byte) ((buf[i] >> 8) & 0xff);
                    }
                    out.write(byt, 0, 2 * n);
                    totale += n;
                    if (totale == n) {
                        AudioDeviceInfo d = r.getRoutedDevice();
                        Log.i(TAG, "DISPOSITIVO: tipo=" + (d == null ? -1 : d.getType()));
                    }
                }
                if (attesa > 0) {
                    try {
                        Thread.sleep(attesa * 1000L);
                    } catch (InterruptedException e) {
                        // niente
                    }
                }
                r.stop();
            } catch (IOException e) {
                Log.e(TAG, "scrittura del file: " + e);
            }
        }
        r.release();
        Log.i(TAG, "LETTI: " + totale);
    }
}
