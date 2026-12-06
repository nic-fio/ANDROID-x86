// Servizio android.hardware.sensors.ISensors/default per i sensori IIO (vedi LEGGIMI.md).
// Parte sempre, anche senza sensori (lista vuota): cosi' il framework trova il servizio dichiarato
// in VINTF e su un PC senza accelerometro non resta nessun errore.
//
// Uso diagnostico (adb root): android.hardware.sensors-service.chuwi --diag [secondi]
// stampa i sensori trovati, la matrice scelta e, ogni secondo, i valori grezzi e quelli nel
// riferimento di Android.
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <android/binder_manager.h>
#include <android/binder_process.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "DrmPannello.h"
#include "SensoriHal.h"
#include "logica/Hwdb.h"
#include "logica/Lettore.h"
#include "logica/Sensori.h"

using aidl::android::hardware::sensors::SensoriHal;
using namespace chuwi::sensori;

namespace {

// Cartella dei file hwdb: si leggono tutti i `*.hwdb` in ordine di nome (60-sensor.hwdb di systemd, poi i nostri).
constexpr const char* kHwdb = "/vendor/etc/chuwi-sensori";

class ProprietaAndroid : public Proprieta {
  public:
    std::string leggi(const std::string& nome, const std::string& predefinito) const override {
        return android::base::GetProperty(nome, predefinito);
    }
};

int diagnosi(const Proprieta& prop, const Hwdb& hwdb, int secondi) {
    std::vector<std::string> diario;
    auto sensori = trovaSensori("", hwdb, prop, &diario);
    for (auto& r : diario) printf("%s\n", r.c_str());
    std::string origRot;
    int rot = rotazioneSchermo(prop, rotazioneDaDrm, &origRot);
    printf("rotazione di installazione del pannello: %d (da %s)\n", rot, origRot.c_str());
    for (auto& s : sensori) {
        std::string orig;
        Matrice m = matriceFinale(s, prop, rot, &orig);
        printf("- %s %s: matrice totale [%s] (%s)\n", s.tipo == Tipo::Accelerometro ? "accelerometro" : s.tipo == Tipo::Giroscopio ? "giroscopio" : "luce",
               s.nome.c_str(), m.testo().c_str(), orig.c_str());
    }
    for (int t = 0; t < secondi; t++) {
        for (auto& s : sensori) {
            Lettore l(s, prop);
            if (s.tipo == Tipo::Luce) {
                float lux;
                if (l.leggiLuce(&lux)) printf("luce %s: %.1f lux\n", s.nome.c_str(), lux);
                continue;
            }
            Vec3 g;
            if (!l.leggiVettore(&g)) {
                printf("%s: lettura fallita\n", s.nome.c_str());
                continue;
            }
            std::string o;
            Vec3 n = matriceFinale(s, prop, rot, &o).applica(g);
            printf("%s %s: grezzo (%.2f, %.2f, %.2f) -> Android (%.2f, %.2f, %.2f)\n",
                   s.tipo == Tipo::Accelerometro ? "accel" : "giro", s.nome.c_str(), g.x, g.y, g.z, n.x, n.y, n.z);
        }
        fflush(stdout);
        if (t + 1 < secondi) sleep(1);
    }
    return 0;
}

}  // namespace

int main(int argc, char** argv) {
    // Il servizio scrive sul logcat con l'etichetta "chuwi-sensori"; --diag su stderr.
    if (argc >= 2 && !strcmp(argv[1], "--diag")) android::base::InitLogging(argv, android::base::StderrLogger);
    else android::base::InitLogging(argv, android::base::LogdLogger());
    android::base::SetDefaultTag("chuwi-sensori");
    ProprietaAndroid prop;
    Hwdb hwdb;
    if (hwdb.caricaCartella(kHwdb) == 0) LOG(WARNING) << "tabella hwdb assente (" << kHwdb << "/*.hwdb): si usano solo le matrici del kernel";

    if (argc >= 2 && !strcmp(argv[1], "--diag")) {
        return diagnosi(prop, hwdb, argc >= 3 ? atoi(argv[2]) : 5);
    }

    std::vector<std::string> diario;
    auto sensori = trovaSensori("", hwdb, prop, &diario);
    for (auto& r : diario) LOG(INFO) << r;

    ABinderProcess_setThreadPoolMaxThreadCount(0);
    auto hal = ndk::SharedRefBase::make<SensoriHal>(std::move(sensori), prop);
    const std::string nome = std::string() + SensoriHal::descriptor + "/default";
    binder_status_t stato = AServiceManager_addService(hal->asBinder().get(), nome.c_str());
    CHECK_EQ(stato, STATUS_OK);
    ABinderProcess_joinThreadPool();
    return EXIT_FAILURE;  // non si deve arrivare qui
}
