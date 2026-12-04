package org.chuwiandroid.scatolanera;

import android.app.PendingIntent;
import android.content.Intent;
import android.graphics.drawable.Icon;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/**
 * Riquadro "Segnalibro" delle impostazioni rapide (scatola nera, binario S). Al tocco apre
 * {@link SegnalibroActivity}, che e' visibile e quindi puo' registrare dal microfono (un servizio in
 * secondo piano riceverebbe silenzio): il lavoro vero lo fa l'attivita'.
 */
public class SegnalibroTile extends TileService {

    @Override
    public void onStartListening() {
        Tile tile = getQsTile();
        if (tile == null) return;
        tile.setIcon(Icon.createWithResource(this, R.drawable.ic_segnalibro));
        tile.setLabel(getString(R.string.tile_label));
        tile.setState(Tile.STATE_INACTIVE);
        tile.updateTile();
    }

    @Override
    public void onClick() {
        Intent intent = new Intent(this, SegnalibroActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent pi = PendingIntent.getActivity(this, 0, intent,
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        startActivityAndCollapse(pi);
    }
}
