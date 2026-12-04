package org.chuwiandroid.provawebview;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.webkit.ConsoleMessage;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * Prova del WebView di sistema (app/browser/prova-browser.sh). Mostra una pagina e scrive nel registro
 * (tag ProvaWebView):
 *   PACCHETTO=<nome> VERSIONE=<versione>   il WebView in uso (WebView.getCurrentWebViewPackage)
 *   PAGINA_FINITA url=<indirizzo>          la pagina e' stata caricata
 *   TITOLO=<titolo>                        titolo della pagina
 *   JS=<risultato>                         risultato di uno script nella pagina (prova che JavaScript gira)
 *   VIDEO_H264=<canPlayType>               il motore sa riprodurre H.264/AAC (codec accesi)
 * La pagina e' quella passata con "am start ... -d <url>", altrimenti una pagina interna.
 */
public class ProvaWebViewActivity extends Activity {
    private static final String TAG = "ProvaWebView";
    private static final String PAGINA_INTERNA =
            "<html><head><title>Pagina interna ProvaWebView</title></head>"
                    + "<body style='background:#fff;font-size:48px'>"
                    + "<h1 style='color:#06c'>WebView di CHUWI-ANDROID</h1>"
                    + "<p id='js'>JavaScript spento</p>"
                    + "<script>document.getElementById('js').textContent='JavaScript acceso: '+(6*7);</script>"
                    + "</body></html>";

    @Override
    protected void onCreate(Bundle stato) {
        super.onCreate(stato);
        WebView vista = new WebView(this);
        WebSettings impostazioni = vista.getSettings();
        impostazioni.setJavaScriptEnabled(true);
        impostazioni.setDomStorageEnabled(true);
        setContentView(vista);

        android.content.pm.PackageInfo pacchetto = WebView.getCurrentWebViewPackage();
        Log.i(TAG, "PACCHETTO=" + (pacchetto == null ? "nessuno" : pacchetto.packageName)
                + " VERSIONE=" + (pacchetto == null ? "?" : pacchetto.versionName));

        vista.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onReceivedTitle(WebView v, String titolo) {
                Log.i(TAG, "TITOLO=" + titolo);
            }

            @Override
            public boolean onConsoleMessage(ConsoleMessage m) {
                Log.i(TAG, "CONSOLE=" + m.message());
                return true;
            }
        });
        vista.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView v, String url) {
                Log.i(TAG, "PAGINA_FINITA url=" + url);
                v.evaluateJavascript("(function(){return document.title + ' | ' + document.body.innerText.length;})()",
                        r -> Log.i(TAG, "JS=" + r));
                v.evaluateJavascript("document.createElement('video').canPlayType("
                        + "'video/mp4; codecs=\"avc1.42E01E, mp4a.40.2\"')",
                        r -> Log.i(TAG, "VIDEO_H264=" + r));
            }

            @Override
            public void onReceivedError(WebView v, android.webkit.WebResourceRequest richiesta,
                    android.webkit.WebResourceError errore) {
                if (richiesta.isForMainFrame()) {
                    Log.i(TAG, "ERRORE url=" + richiesta.getUrl() + " " + errore.getDescription());
                }
            }
        });

        android.net.Uri indirizzo = getIntent().getData();
        if (indirizzo != null) {
            vista.loadUrl(indirizzo.toString());
        } else {
            vista.loadDataWithBaseURL("https://prova.invalid/", PAGINA_INTERNA, "text/html", "utf-8", null);
        }
    }
}
