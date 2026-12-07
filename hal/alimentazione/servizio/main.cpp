/*
 * Servizio health di CHUWI-ANDROID: identico all'esempio di AOSP
 * (hardware/interfaces/health/aidl/default/main.cpp, Apache-2.0) tranne la classe HealthChuwi, che
 * estende Health ridefinendo UpdateHealthInfo come AOSP prevede (health-impl/Health.h) per i
 * dispositivi senza alimentatore nel kernel. Vedi LEGGIMI.md.
 *
 * Il difetto: alcuni tablet (Chuwi Hi10 Max) caricano ma il kernel non espone nessun alimentatore in
 * /sys/class/power_supply (solo la batteria). Android decide il fulmine da chargerAcOnline/Usb/...: senza
 * alimentatore e' sempre false, anche con batteria "Charging". Regola generica, nessun nome di modello:
 *  - se esiste almeno un alimentatore, nessuna correzione (decide il kernel, come oggi);
 *  - altrimenti, con la batteria presente: stato CHARGING -> chargerAcOnline = true; FULL -> true solo se
 *    prima era "collegato" (CHARGING o FULL gia' collegato), per non tenere il fulmine su un tablet carico
 *    e staccato; ogni altro stato -> nessuna correzione.
 * Esito nella proprieta' vendor.chuwi.health.alimentatore: "vero" (c'e' un alimentatore nel kernel),
 * "dedotto" (nessun alimentatore e collegamento dedotto dallo stato della batteria), "nessuno" (nessun
 * alimentatore e nessuna correzione in questo momento).
 */

#include <android-base/file.h>
#include <android-base/logging.h>
#include <android-base/properties.h>
#include <android-base/strings.h>
#include <android/binder_interface_utils.h>
#include <dirent.h>
#include <health-impl/Health.h>
#include <health/utils.h>

#include <memory>
#include <mutex>
#include <string>

#ifndef CHARGER_FORCE_NO_UI
#define CHARGER_FORCE_NO_UI 0
#endif

#if !CHARGER_FORCE_NO_UI
#include <health-impl/ChargerUtils.h>
#endif

using aidl::android::hardware::health::BatteryStatus;
using aidl::android::hardware::health::HalHealthLoop;
using aidl::android::hardware::health::Health;
using aidl::android::hardware::health::HealthInfo;

#if !CHARGER_FORCE_NO_UI
using aidl::android::hardware::health::charger::ChargerCallback;
using aidl::android::hardware::health::charger::ChargerModeMain;
#endif

static constexpr const char* gInstanceName = "default";
static constexpr std::string_view gChargerArg{"--charger"};
static constexpr const char* kPowerSupplyPath = "/sys/class/power_supply";
static constexpr const char* kPropAlimentatore = "vendor.chuwi.health.alimentatore";

namespace {

// C'e' almeno un alimentatore (qualunque power_supply che non sia una batteria) in sysfs? Si legge a ogni
// chiamata: poche voci, e cosi' vale anche per quelli che compaiono o spariscono a sistema acceso.
// Le voci con scope "Device" sono periferiche (batteria di un mouse, ...) e non contano; una voce senza
// "type" leggibile o di tipo "Unknown" non e' un alimentatore (stesso criterio di BatteryMonitor).
bool EsisteAlimentatore() {
    std::unique_ptr<DIR, decltype(&closedir)> dir(opendir(kPowerSupplyPath), closedir);
    if (!dir) return false;
    while (struct dirent* de = readdir(dir.get())) {
        if (de->d_name[0] == '.') continue;
        const std::string base = std::string(kPowerSupplyPath) + "/" + de->d_name;
        std::string tipo;
        if (!android::base::ReadFileToString(base + "/type", &tipo)) continue;
        tipo = android::base::Trim(tipo);
        if (tipo.empty() || tipo == "Battery" || tipo == "Unknown") continue;
        std::string scope;
        if (android::base::ReadFileToString(base + "/scope", &scope) &&
            android::base::Trim(scope) == "Device") {
            continue;
        }
        return true;
    }
    return false;
}

}  // namespace

namespace aidl::android::hardware::health {

class HealthChuwi : public Health {
  public:
    // Eredita il costruttore.
    using Health::Health;
    virtual ~HealthChuwi() {}

  protected:
    void UpdateHealthInfo(HealthInfo* health_info) override;

  private:
    void ImpostaEsito(const char* esito);

    std::mutex mutex_;                 // getHealthInfo arriva da piu' thread (binder e ciclo di eventi)
    bool collegato_dedotto_ = false;   // ultimo collegamento dedotto (memoria per lo stato FULL)
    bool registrato_ = false;          // la riga di log della prima attivazione e' gia' uscita
    std::string esito_;                // ultimo valore scritto nella proprieta'
};

void HealthChuwi::ImpostaEsito(const char* esito) {
    if (esito_ == esito) return;
    esito_ = esito;
    if (!::android::base::SetProperty(kPropAlimentatore, esito)) {
        LOG(WARNING) << "Cannot set " << kPropAlimentatore << " to " << esito;
    }
}

void HealthChuwi::UpdateHealthInfo(HealthInfo* health_info) {
    std::lock_guard<std::mutex> lock(mutex_);

    if (EsisteAlimentatore()) {
        collegato_dedotto_ = false;
        ImpostaEsito("vero");
        return;
    }

    bool collegato = false;
    if (health_info->batteryPresent) {
        switch (health_info->batteryStatus) {
            case BatteryStatus::CHARGING:
                collegato = true;
                break;
            case BatteryStatus::FULL:
                collegato = collegato_dedotto_;
                break;
            default:  // DISCHARGING, NOT_CHARGING, UNKNOWN: nessuna correzione
                break;
        }
    }

    if (collegato) {
        if (!registrato_) {
            registrato_ = true;
            LOG(INFO) << "No power supply exposed by the kernel, battery is " << toString(health_info->batteryStatus)
                      << ": reporting AC online (" << kPropAlimentatore << "=dedotto)";
        }
        health_info->chargerAcOnline = true;
        ImpostaEsito("dedotto");
    } else {
        ImpostaEsito("nessuno");
    }
    collegato_dedotto_ = collegato;
}

}  // namespace aidl::android::hardware::health

int main(int argc, char** argv) {
#ifdef __ANDROID_RECOVERY__
    android::base::InitLogging(argv, android::base::KernelLogger);
#endif

    // make a default health service
    auto config = std::make_unique<healthd_config>();
    ::android::hardware::health::InitHealthdConfig(config.get());
    auto binder = ndk::SharedRefBase::make<aidl::android::hardware::health::HealthChuwi>(
            gInstanceName, std::move(config));

    if (argc >= 2 && argv[1] == gChargerArg) {
#if !CHARGER_FORCE_NO_UI
        // Come l'esempio di AOSP (ro.charger.no_ui=true corrisponde a togliere la riga sotto).
        return ChargerModeMain(binder, std::make_shared<ChargerCallback>(binder));
#endif

        LOG(INFO) << "Starting charger mode without UI.";
    } else {
        LOG(INFO) << "Starting health HAL.";
    }

    auto hal_health_loop = std::make_shared<HalHealthLoop>(binder, binder);
    return hal_health_loop->StartLoop();
}
