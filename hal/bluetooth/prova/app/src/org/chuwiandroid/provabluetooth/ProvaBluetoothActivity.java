package org.chuwiandroid.provabluetooth;

import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothManager;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanResult;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Bundle;
import android.os.Handler;
import android.util.Log;

import java.util.HashSet;
import java.util.Set;

/**
 * App di PROVA del componente Bluetooth (non e' nell'immagine). Fa una ricerca con la ricerca
 * classica (startDiscovery) e con quella a basso consumo (BluetoothLeScanner) e scrive nel
 * registro, tag ProvaBluetooth:
 *   ADATTATORE: <si|no> stato=<n>
 *   RICERCA_AVVIATA: <true|false>
 *   BLE_AVVIATA: <si|errore n>
 *   TROVATO: <indirizzo> <nome> (<classica|ble>)
 *   FINE: classici=<n> ble=<n>
 * Il permesso BLUETOOTH_SCAN va concesso prima con "pm grant" (lo fa prova-bluetooth.sh).
 */
public class ProvaBluetoothActivity extends Activity {
    private static final String TAG = "ProvaBluetooth";
    private static final long DURATA_MS = 12000;

    private final Set<String> classici = new HashSet<>();
    private final Set<String> ble = new HashSet<>();
    private BluetoothAdapter adapter;
    private BluetoothLeScanner scanner;

    private final BroadcastReceiver ricevitore = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (BluetoothDevice.ACTION_FOUND.equals(intent.getAction())) {
                BluetoothDevice d = intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice.class);
                if (d != null && classici.add(d.getAddress())) {
                    Log.i(TAG, "TROVATO: " + d.getAddress() + " " + d.getName() + " (classica)");
                }
            }
        }
    };

    private final ScanCallback richiamo = new ScanCallback() {
        @Override
        public void onScanResult(int callbackType, ScanResult r) {
            String a = r.getDevice().getAddress();
            if (ble.add(a)) {
                Log.i(TAG, "TROVATO: " + a + " " + r.getDevice().getName() + " (ble)");
            }
        }

        @Override
        public void onScanFailed(int errorCode) {
            Log.i(TAG, "BLE_AVVIATA: errore " + errorCode);
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        BluetoothManager m = getSystemService(BluetoothManager.class);
        adapter = m == null ? null : m.getAdapter();
        if (adapter == null) {
            Log.i(TAG, "ADATTATORE: no stato=-1");
            Log.i(TAG, "FINE: classici=0 ble=0");
            finish();
            return;
        }
        Log.i(TAG, "ADATTATORE: si stato=" + adapter.getState());
        registerReceiver(ricevitore, new IntentFilter(BluetoothDevice.ACTION_FOUND));
        try {
            Log.i(TAG, "RICERCA_AVVIATA: " + adapter.startDiscovery());
            scanner = adapter.getBluetoothLeScanner();
            if (scanner != null) {
                scanner.startScan(richiamo);
                Log.i(TAG, "BLE_AVVIATA: si");
            } else {
                Log.i(TAG, "BLE_AVVIATA: errore scanner nullo");
            }
        } catch (SecurityException e) {
            Log.i(TAG, "RICERCA_AVVIATA: false (permesso: " + e.getMessage() + ")");
        }
        new Handler(getMainLooper()).postDelayed(this::termina, DURATA_MS);
    }

    private void termina() {
        try {
            if (scanner != null) scanner.stopScan(richiamo);
            adapter.cancelDiscovery();
        } catch (SecurityException e) {
            // niente da fermare
        }
        Log.i(TAG, "FINE: classici=" + classici.size() + " ble=" + ble.size());
        finish();
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        try {
            unregisterReceiver(ricevitore);
        } catch (IllegalArgumentException e) {
            // mai registrato
        }
    }
}
