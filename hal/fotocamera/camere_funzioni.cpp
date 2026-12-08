// chuwi-camere-funzioni (R-D5b): sceglie all'avvio quali funzioni hardware di fotocamera dichiarare
// (android.hardware.camera = posteriore, android.hardware.camera.front, e con loro camera.any), in modo che
// siano coerenti con le fotocamere che la macchina ha davvero. Vedi LEGGIMI.md e analisi/fotocamere-usb-verso.md.
//
// Le funzioni sono file letti una volta da system_server (SystemConfig), quindi la scelta va fatta prima che
// apexd attivi gli APEX non di bootstrap (restart apexd in post-fs-data): le funzioni stanno in due APEX di soli
// permessi, com.chuwiandroid.camera.front e .back, e qui si spengono con ro.boot.vendor.apex.<nome>=none
// (system/apex/apexd/apex_file_repository.cpp, StorePreInstalledApex). Se il servizio non gira o fallisce, nessuna
// proprieta' e gli APEX restano accesi: lo stato di prima (camera + camera.front dichiarate). Una webcam esterna
// collegata a caldo non cambia nulla qui: resta camera.external (hal/webcam).
//
// Fotocamere cercate:
//  - USB interne (removable=fixed), con il verso di chuwi/verso_usb.h (lo stesso codice del provider "external"):
//    si aspetta che l'USB si assesti (nessun nuovo dispositivo per 500 ms, al massimo 3 s);
//  - MIPI/IPU (sensori di immagine descritti da ACPI e presenti, _STA bit 0): un sensore = frontale, due o piu' = frontale
//    e posteriore (il verso preciso lo conosce libcamera solo dopo il caricamento dei driver: qui basta il numero).
// Ripiego manuale: androidboot.chuwi.camere=auto|nessuna|frontale|posteriore|entrambe (ro.boot.chuwi.camere).
//
// Uso: chuwi-camere-funzioni [--sys RADICE] [--stampa]
//   --sys RADICE  radice di sysfs (prove sull'host con alberi finti); --stampa: solo scrive la decisione, nessuna proprieta'.
#include <chuwi/verso_usb.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <regex>
#include <string>
#include <thread>
#include <vector>

#ifdef __ANDROID__
#include <android-base/properties.h>
#include <android/log.h>
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "chuwi-camere", __VA_ARGS__)
#else
#define LOGI(...) (std::fprintf(stderr, "chuwi-camere: " __VA_ARGS__), std::fputc('\n', stderr))
#endif

namespace fs = std::filesystem;
using namespace std::chrono;

namespace {

constexpr int kAttesaMaxMs = 3000;
constexpr int kAssestamentoMs = 500;

std::string leggi(const fs::path& p) {
    std::string s;
    if (FILE* f = std::fopen(p.c_str(), "r")) {
        char b[256];
        if (std::fgets(b, sizeof b, f)) s = b;
        std::fclose(f);
    }
    while (!s.empty() && (s.back() == '\n' || s.back() == ' ')) s.pop_back();
    return s;
}

int contaUsb(const fs::path& base) {
    std::error_code ec;
    int n = 0;
    for (fs::directory_iterator it(base / "bus" / "usb" / "devices", ec), fine; !ec && it != fine; it.increment(ec)) ++n;
    return n;
}

// Aspetta che l'enumerazione USB si assesti: almeno un dispositivo (i root hub) e nessun cambiamento per kAssestamentoMs.
void aspettaUsb(const fs::path& base) {
    const auto t0 = steady_clock::now();
    auto ultimoCambio = t0;
    int ultimo = -1;
    for (;;) {
        const auto ora = steady_clock::now();
        const int n = contaUsb(base);
        if (n != ultimo) {
            ultimo = n;
            ultimoCambio = ora;
        }
        if (n > 0 && duration_cast<milliseconds>(ora - ultimoCambio).count() >= kAssestamentoMs) break;
        if (duration_cast<milliseconds>(ora - t0).count() >= kAttesaMaxMs) {
            LOGI("attesa USB scaduta (%d dispositivi)", ultimo);
            break;
        }
        std::this_thread::sleep_for(milliseconds(100));
    }
    LOGI("USB assestata: %d dispositivi dopo %lld ms", ultimo,
         static_cast<long long>(duration_cast<milliseconds>(steady_clock::now() - t0).count()));
}

// Sensori di immagine descritti da ACPI e presenti (_STA bit 0). Prefissi di HID dei sensori comuni su tablet e portatili
// (Intel INT347x, escluso il PMIC INT3472; GalaxyCore, OmniVision, Himax, Sony, ...).
int contaSensoriMipi(const fs::path& base) {
    static const std::regex sensore(
        "^(GCTI[0-9A-Z]+|OVTI[0-9A-Z]+|INT347[0-9A-F]|INT33BE|HIMX[0-9A-Z]+|SONY[0-9A-Z]+|IMX[0-9A-Z]+|SAMS[0-9A-Z]+|"
        "OV[0-9]{4}|GC[0-9]{4}|S5K[0-9A-Z]+|AR[0-9]{4}|HI[0-9]{3})(:[0-9a-f]+)?$",
        std::regex::icase);
    std::error_code ec;
    int n = 0;
    for (fs::directory_iterator it(base / "bus" / "acpi" / "devices", ec), fine; !ec && it != fine; it.increment(ec)) {
        const std::string nome = it->path().filename().string();
        if (!std::regex_match(nome, sensore)) continue;
        if (nome.rfind("INT3472", 0) == 0) continue;
        const std::string st = leggi(it->path() / "status");
        const long v = st.empty() ? 0 : std::strtol(st.c_str(), nullptr, 0);
        if (v & 1) ++n;
    }
    return n;
}

#ifdef __ANDROID__
bool impostaProp(const std::string& nome, const std::string& valore) { return android::base::SetProperty(nome, valore); }
std::string leggiProp(const std::string& nome) { return android::base::GetProperty(nome, ""); }
#else
bool impostaProp(const std::string&, const std::string&) { return true; }
std::string leggiProp(const std::string&) { return ""; }
#endif

}  // namespace

int main(int argc, char** argv) {
    std::string radice;
    bool soloStampa = false;
    for (int i = 1; i < argc; ++i) {
        if (!std::strcmp(argv[i], "--sys") && i + 1 < argc) radice = argv[++i];
        else if (!std::strcmp(argv[i], "--stampa")) soloStampa = true;
        else {
            std::fprintf(stderr, "uso: %s [--sys RADICE] [--stampa]\n", argv[0]);
            return 2;
        }
    }
    const fs::path base = radice.empty() ? fs::path("/sys") : fs::path(radice);

    bool davanti = false, dietro = false;
    std::string fonte;
    std::string ripiego = leggiProp("ro.boot.chuwi.camere");
    if (ripiego == "nessuna" || ripiego == "frontale" || ripiego == "posteriore" || ripiego == "entrambe") {
        davanti = ripiego == "frontale" || ripiego == "entrambe";
        dietro = ripiego == "posteriore" || ripiego == "entrambe";
        fonte = "ripiego:" + ripiego;
    } else {
        aspettaUsb(base);
        int usbDavanti = 0, usbDietro = 0, usbEsterne = 0;
        for (const auto& c : chuwi::versousb::elencaCamereUsb(radice)) {
            LOGI("camera USB %s: %s (%s)", c.usb.c_str(), chuwi::versousb::nomeVerso(c.verso), c.motivo.c_str());
            if (!c.interna) ++usbEsterne;
            else if (c.verso == chuwi::versousb::Verso::Frontale) ++usbDavanti;
            else ++usbDietro;
        }
        const int mipi = contaSensoriMipi(base);
        davanti = usbDavanti > 0 || mipi >= 1;
        dietro = usbDietro > 0 || mipi >= 2;
        fonte = "usb:" + std::to_string(usbDavanti) + "f" + std::to_string(usbDietro) + "p" + std::to_string(usbEsterne) +
                "e,mipi:" + std::to_string(mipi);
    }
    std::printf("frontale=%d posteriore=%d fonte=%s\n", davanti, dietro, fonte.c_str());
    LOGI("funzioni: frontale=%d posteriore=%d fonte=%s", davanti, dietro, fonte.c_str());
    if (soloStampa) return 0;

    // Spegne l'APEX di cio' che non c'e'; quello che c'e' resta com'e' (acceso di serie).
    if (!davanti && !impostaProp("ro.boot.vendor.apex.com.chuwiandroid.camera.front", "none"))
        LOGI("impossibile spegnere com.chuwiandroid.camera.front");
    if (!dietro && !impostaProp("ro.boot.vendor.apex.com.chuwiandroid.camera.back", "none"))
        LOGI("impossibile spegnere com.chuwiandroid.camera.back");
    impostaProp("vendor.chuwi.camere.frontale", davanti ? "1" : "0");
    impostaProp("vendor.chuwi.camere.posteriore", dietro ? "1" : "0");
    impostaProp("vendor.chuwi.camere.fonte", fonte);
    return 0;
}
