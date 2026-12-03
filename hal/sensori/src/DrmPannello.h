#pragma once

namespace chuwi::sensori {

// Rotazione di installazione (0/90/180/270) dichiarata dal kernel per il pannello interno (il primo
// connettore collegato interno, altrimenti il primo collegato); 0 se non dichiara nulla o non c'e' DRM.
int rotazioneDaDrm();

}  // namespace chuwi::sensori
