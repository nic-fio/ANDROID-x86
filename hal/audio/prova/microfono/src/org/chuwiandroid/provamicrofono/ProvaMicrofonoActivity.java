package org.chuwiandroid.provamicrofono;

import android.app.Activity;
import android.media.AudioFormat;
import android.media.AudioDeviceInfo;
import android.media.AudioRecord;
import android.media.MediaRecorder;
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
 * Richiede il permesso RECORD_AUDIO (lo concede prova-microfono.sh con "pm grant"). Parte da "am start" e si chiude da sola.
 */
public class ProvaMicrofonoActivity extends Activity {
    private static final String TAG = "ProvaMicrofono";
    private static final int FREQ_CAMPIONAMENTO = 48000;
    private static final int SECONDI = 5;

    @Override
    protected void onCreate(Bundle stato) {
        super.onCreate(stato);
        new Thread(this::registra, "ProvaMicrofono").start();
    }

    private void registra() {
        int canali = getIntent().getIntExtra("canali", 1);
        int maschera = canali == 2 ? AudioFormat.CHANNEL_IN_STEREO : AudioFormat.CHANNEL_IN_MONO;
        int minimo = AudioRecord.getMinBufferSize(FREQ_CAMPIONAMENTO, maschera, AudioFormat.ENCODING_PCM_16BIT);
        Log.i(TAG, "BUFFER MINIMO: " + minimo);
        AudioRecord r = new AudioRecord.Builder()
                .setAudioSource(MediaRecorder.AudioSource.MIC)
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
            File f = new File(getFilesDir(), "registrazione.raw");
            try (FileOutputStream out = new FileOutputStream(f)) {
                r.startRecording();
                Log.i(TAG, "STATO REGISTRAZIONE: " + r.getRecordingState());
                int voluti = FREQ_CAMPIONAMENTO * SECONDI * canali; // campioni, non fotogrammi
                short[] buf = new short[4096];
                byte[] byt = new byte[buf.length * 2];
                long fine = System.currentTimeMillis() + (SECONDI + 5) * 1000L; // tetto, se la lettura si blocca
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
                r.stop();
            } catch (IOException e) {
                Log.e(TAG, "scrittura del file: " + e);
            }
        }
        r.release();
        Log.i(TAG, "LETTI: " + totale);
        Log.i(TAG, "FINE: ok");
        runOnUiThread(this::finish);
    }
}
