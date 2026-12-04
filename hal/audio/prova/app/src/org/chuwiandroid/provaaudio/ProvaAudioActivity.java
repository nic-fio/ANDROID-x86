package org.chuwiandroid.provaaudio;

import android.app.Activity;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.os.Bundle;
import android.util.Log;

/**
 * App di PROVA del componente audio (non e' nell'immagine). Suona un tono di 440 Hz (stereo, 44100 Hz,
 * 16 bit, ampiezza meta' della scala) per 4 secondi con AudioTrack, uso MEDIA, e scrive nel registro,
 * tag ProvaAudio:
 *   TRACCIA: stato=<n>        (1 = AudioTrack inizializzata)
 *   SCRITTI: <n>              (campioni scritti, 0 o negativo = errore)
 *   FINE: ok
 * Parte da "am start" (lo fa prova-audio.sh) e si chiude da sola.
 */
public class ProvaAudioActivity extends Activity {
    private static final String TAG = "ProvaAudio";
    private static final int FREQ_CAMPIONAMENTO = 44100;
    private static final double FREQ_TONO = 440.0;
    private static final int SECONDI = 4;

    @Override
    protected void onCreate(Bundle stato) {
        super.onCreate(stato);
        new Thread(this::suona, "ProvaAudio").start();
    }

    private void suona() {
        int n = FREQ_CAMPIONAMENTO * SECONDI;
        short[] stereo = new short[n * 2];
        for (int i = 0; i < n; i++) {
            short v = (short) (16000 * Math.sin(2 * Math.PI * FREQ_TONO * i / FREQ_CAMPIONAMENTO));
            stereo[2 * i] = v;
            stereo[2 * i + 1] = v;
        }
        AudioTrack t = new AudioTrack.Builder()
                .setAudioAttributes(new AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build())
                .setAudioFormat(new AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(FREQ_CAMPIONAMENTO)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                        .build())
                .setBufferSizeInBytes(stereo.length * 2)
                .build();
        Log.i(TAG, "TRACCIA: stato=" + t.getState());
        if (t.getState() == AudioTrack.STATE_INITIALIZED) {
            t.play();
            int scritti = t.write(stereo, 0, stereo.length);
            Log.i(TAG, "SCRITTI: " + scritti);
            try {
                Thread.sleep(SECONDI * 1000L + 500);
            } catch (InterruptedException e) {
                // si chiude comunque
            }
            t.stop();
        }
        t.release();
        Log.i(TAG, "FINE: ok");
        runOnUiThread(this::finish);
    }
}
