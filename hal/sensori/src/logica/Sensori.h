// Rilevamento dei sensori IIO e scelta dell'orientamento (matrice di montaggio): logica pura,
// senza dipendenze da Android, provata sul server con g++ (prova/logica.sh).
#pragma once

#include <functional>
#include <string>
#include <vector>

#include "Hwdb.h"
#include "Matrice.h"

namespace chuwi::sensori {

// Accesso alle proprieta' di sistema (in Android: android::base::GetProperty; nelle prove: una mappa).
class Proprieta {
  public:
    virtual ~Proprieta() = default;
    virtual std::string leggi(const std::string& nome, const std::string& predefinito = "") const = 0;
};

// Nomi delle proprieta' (tutte rilette a ogni accensione di un sensore: si correggono con
// `setprop` senza ricompilare e senza riavviare).
inline constexpr const char* kPropMatrice = "persist.vendor.chuwi.sensori.matrice";
inline constexpr const char* kPropMatriceFinale = "persist.vendor.chuwi.sensori.matrice_finale";
inline constexpr const char* kPropSchermo = "persist.vendor.chuwi.sensori.schermo";
inline constexpr const char* kPropHwdb = "persist.vendor.chuwi.sensori.hwdb";
// Rotazione in piu' (0/90/180/270 gradi) applicata per ultima, sopra a tutto il resto: il rimedio piu'
// semplice se i valori che Android riceve sono ruotati di un multiplo di 90 gradi (vedi LEGGIMI.md).
inline constexpr const char* kPropCorrezione = "persist.vendor.chuwi.sensori.correzione";
// Solo build debuggable (ro.debuggable=1): accelerometro simulato.
inline constexpr const char* kPropProvaAttiva = "debug.chuwi.sensori.prova_attiva";
inline constexpr const char* kPropProva = "debug.chuwi.sensori.prova";

enum class Tipo { Accelerometro, Giroscopio, Luce };

struct SensoreDescr {
    Tipo tipo = Tipo::Accelerometro;
    std::string nome;         // es. "da217"
    std::string dispositivo;  // es. "iio:device0"; "simulato" per la prova
    // Accelerometro e giroscopio: file dei tre assi, scala (m/s^2 o rad/s per unita') e scostamento.
    std::string raw[3];
    double scala[3] = {1, 1, 1};
    double offset[3] = {0, 0, 0};
    // Luce: file e modo (in lux gia' pronti, oppure grezzo * scala + offset).
    std::string fileLuce;
    bool luceInLux = false;
    double scalaLuce = 1, offsetLuce = 0;
    // Matrice sensore -> riferimento del PANNELLO (come ACCEL_MOUNT_MATRIX di systemd) e da dove viene.
    Matrice montaggio;
    std::string origineMontaggio = "predefinita (identita')";
    bool simulato = false;
};

// Cerca i sensori sotto <radice>/sys/bus/iio/devices e sceglie quelli da esporre (al piu' un
// accelerometro, un giroscopio, un sensore di luce). `diario` riceve il racconto delle scelte.
// <radice> e' "" (o "/") su Android; nelle prove e' la cartella con un finto /sys.
std::vector<SensoreDescr> trovaSensori(const std::string& radice, const Hwdb& hwdb, const Proprieta& prop,
                                       std::vector<std::string>* diario);

// Rotazione di installazione del pannello (0/90/180/270). Ordine: proprieta' kPropSchermo (se non
// "auto"); poi, come SurfaceFlinger: se debug.sf.ignore_hwc_physical_display_orientation=1 vale
// ro.surface_flinger.primary_display_orientation, altrimenti il "panel orientation" del connettore
// DRM interno (funzione `daDrm`, in Android legge /dev/dri; ritorna 0 se non c'e').
int rotazioneSchermo(const Proprieta& prop, const std::function<int()>& daDrm, std::string* origine);

// Matrice totale sensore -> riferimento NATURALE del dispositivo (quello di Android), per un sensore
// trovato da trovaSensori. Ordine: kPropMatriceFinale; altrimenti
// daPannelloANaturale(rotazione) * C * (kPropMatrice oppure s.montaggio), con C = daLinuxAdAndroid() per
// accelerometro e giroscopio IIO veri (non luce, non simulati: C = identita'). Per i sensori simulati il
// montaggio e' sempre l'identita'. Alla fine, in ogni caso, kPropCorrezione (se 90/180/270).
Matrice matriceFinale(const SensoreDescr& s, const Proprieta& prop, int rotazione, std::string* origine);

}  // namespace chuwi::sensori
