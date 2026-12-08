// CHUWI-ANDROID, R-D5a: verso (frontale / posteriore / esterna) delle fotocamere USB, dalle informazioni del firmware.
// Solo libreria standard di C++17: la usano il provider "external camera" di AOSP (patch-aosp/fotocamere) e il servizio
// chuwi-camere-funzioni (hal/fotocamera), cosi' le funzioni dichiarate e il verso delle camere non possono contraddirsi, e la
// provano sull'host alberi sysfs finti (radice di sysfs come parametro, "" = /sys). Vedi analisi/fotocamere-usb-verso.md.
//
// Ordine degli indizi (decisione del 2026-12-08):
//  1. removable del dispositivo USB (sysfs, dal firmware ACPI _UPC/_PLD o dall'hub): solo "fixed" vale come camera interna;
//     "removable", "unknown" o assente = esterna (un hub esterno comune da' "unknown");
//  2. physical_location/panel (ACPI _PLD): front / back;
//  3. il nome (V4L2, product, interface USB): parola che comincia per "front", oppure "rear" / "back".
//  Camera interna senza indizi = FRONTALE. Rifinitura: fra esattamente due camere interne, se una e' indicata
//  esplicitamente frontale (o posteriore) e l'altra non ha indizi, l'altra e' l'opposta (caso tipico dei tablet: "Front Cam" e "8M").
#ifndef CHUWI_VERSO_USB_H_
#define CHUWI_VERSO_USB_H_

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <system_error>
#include <vector>

namespace chuwi {
namespace versousb {

enum class Verso { Esterna, Frontale, Posteriore };

inline const char* nomeVerso(Verso v) {
    return v == Verso::Frontale ? "frontale" : v == Verso::Posteriore ? "posteriore" : "esterna";
}

struct Camera {
    std::string usb;      // nome del dispositivo USB (es. "3-9")
    std::string cartella; // percorso reale della cartella del dispositivo USB
    bool interna = false; // removable == fixed
    Verso verso = Verso::Esterna;
    bool esplicito = false; // verso da panel o da nome (non dal ripiego)
    std::string motivo;     // per i registri
};

namespace detail {
namespace fs = std::filesystem;

inline std::string leggi(const fs::path& p) {
    std::ifstream f(p);
    std::string s;
    if (f) std::getline(f, s);
    while (!s.empty() && (s.back() == '\r' || s.back() == ' ' || s.back() == '\t')) s.pop_back();
    return s;
}

inline std::string minuscolo(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

// Parole del nome (separate da tutto cio' che non e' lettera o cifra) che dicono il verso.
// 1 = frontale, 2 = posteriore, 0 = nessun indizio o indizi contrastanti.
inline int versoDalNome(const std::string& nome) {
    bool davanti = false, dietro = false;
    std::string parola;
    auto chiudi = [&] {
        if (parola.rfind("front", 0) == 0) davanti = true;
        if (parola == "rear" || parola == "back") dietro = true;
        parola.clear();
    };
    for (char c : minuscolo(nome)) {
        if (std::isalnum(static_cast<unsigned char>(c))) parola += c;
        else chiudi();
    }
    chiudi();
    return davanti == dietro ? 0 : (davanti ? 1 : 2);
}

inline bool eDispositivoUsb(const fs::path& d) { return fs::exists(d / "idVendor"); }

// Dalla cartella di un nodo V4L2 (<sys>/class/video4linux/videoN) o di un'interfaccia sale al dispositivo USB.
inline std::string saleAlDispositivoUsb(const std::string& radice, const std::string& nodo) {
    std::error_code ec;
    fs::path base = radice.empty() ? fs::path("/sys") : fs::path(radice);
    fs::path p = fs::canonical(base / "class" / "video4linux" / nodo / "device", ec);
    if (ec) return "";
    for (int i = 0; i < 5 && !p.empty() && p != p.root_path(); ++i, p = p.parent_path()) {
        if (eDispositivoUsb(p)) return p.string();
    }
    return "";
}

// Verso di un dispositivo USB dai soli indizi del firmware e del nome (senza la rifinitura fra due camere).
inline Camera classificaDispositivo(const std::string& cartella, const std::vector<std::string>& nomi) {
    Camera c;
    fs::path d(cartella);
    c.cartella = cartella;
    c.usb = d.filename().string();
    const std::string rimovibile = leggi(d / "removable");
    if (rimovibile != "fixed") {
        c.motivo = "removable=" + (rimovibile.empty() ? std::string("assente") : rimovibile) + ": esterna";
        return c;
    }
    c.interna = true;
    const std::string pannello = minuscolo(leggi(d / "physical_location" / "panel"));
    if (pannello == "front") {
        c.verso = Verso::Frontale; c.esplicito = true; c.motivo = "fixed, panel=front";
        return c;
    }
    if (pannello == "back") {
        c.verso = Verso::Posteriore; c.esplicito = true; c.motivo = "fixed, panel=back";
        return c;
    }
    int n = 0;
    for (const auto& s : nomi) {
        n = versoDalNome(s);
        if (n) break;
    }
    if (n) {
        c.verso = n == 1 ? Verso::Frontale : Verso::Posteriore; c.esplicito = true;
        c.motivo = std::string("fixed, nome indica ") + nomeVerso(c.verso);
        return c;
    }
    c.verso = Verso::Frontale;
    c.motivo = "fixed senza indizi: frontale";
    return c;
}

inline bool haInterfacciaVideo(const fs::path& d, std::vector<std::string>* nomi) {
    bool video = false;
    std::error_code ec;
    for (fs::directory_iterator it(d, ec), fine; !ec && it != fine; it.increment(ec)) {
        const std::string n = it->path().filename().string();
        if (n.rfind(d.filename().string() + ":", 0) != 0) continue;  // solo le interfacce "<dev>:C.I"
        // 0e = Video; la 0e/01 (controllo) e la 0e/02 (flusso) sono della stessa camera
        if (leggi(it->path() / "bInterfaceClass") == "0e") {
            video = true;
            const std::string i = leggi(it->path() / "interface");
            if (!i.empty()) nomi->push_back(i);
        }
    }
    return video;
}
}  // namespace detail

// Tutte le camere USB (dispositivi con un'interfaccia di classe Video), con il verso gia' rifinito.
// Il dispositivo USB e' quello con idVendor sotto <sys>/bus/usb/devices.
inline std::vector<Camera> elencaCamereUsb(const std::string& radice = "") {
    namespace fs = detail::fs;
    const fs::path base = radice.empty() ? fs::path("/sys") : fs::path(radice);
    std::vector<Camera> out;
    std::error_code ec;
    std::vector<fs::path> voci;
    for (fs::directory_iterator it(base / "bus" / "usb" / "devices", ec), fine; !ec && it != fine; it.increment(ec))
        voci.push_back(it->path());
    std::sort(voci.begin(), voci.end());
    for (const auto& v : voci) {
        const std::string nome = v.filename().string();
        if (nome.find(':') != std::string::npos || nome.rfind("usb", 0) == 0) continue;  // interfacce e root hub
        std::error_code e2;
        fs::path reale = fs::canonical(v, e2);
        if (e2 || !detail::eDispositivoUsb(reale)) continue;
        std::vector<std::string> nomi;
        if (!detail::haInterfacciaVideo(reale, &nomi)) continue;
        nomi.push_back(detail::leggi(reale / "product"));
        // il nome V4L2 ("... : Front Cam") sta nei nodi video: si cerca quello che sale a questo dispositivo
        for (fs::directory_iterator it(base / "class" / "video4linux", e2), fine; !e2 && it != fine; it.increment(e2)) {
            if (detail::saleAlDispositivoUsb(radice, it->path().filename().string()) == reale.string())
                nomi.push_back(detail::leggi(it->path() / "name"));
        }
        Camera c = detail::classificaDispositivo(reale.string(), nomi);
        c.usb = nome;
        out.push_back(c);
    }
    // Rifinitura: esattamente due camere interne, una esplicita e l'altra no.
    std::vector<Camera*> interne;
    for (auto& c : out) if (c.interna) interne.push_back(&c);
    if (interne.size() == 2 && interne[0]->esplicito != interne[1]->esplicito) {
        Camera* esplicita = interne[0]->esplicito ? interne[0] : interne[1];
        Camera* altra = interne[0]->esplicito ? interne[1] : interne[0];
        altra->verso = esplicita->verso == Verso::Frontale ? Verso::Posteriore : Verso::Frontale;
        altra->motivo = std::string("fixed senza indizi, l'altra camera interna e' ") + nomeVerso(esplicita->verso) +
                        ": " + nomeVerso(altra->verso);
    }
    return out;
}

// Verso del nodo /dev/videoN (nodo = "videoN" o "/dev/videoN"). Esterna se il nodo non e' di una camera USB.
inline Camera versoDelNodo(const std::string& nodo, const std::string& radice = "") {
    std::string n = nodo;
    const auto pos = n.rfind('/');
    if (pos != std::string::npos) n = n.substr(pos + 1);
    const std::string usb = detail::saleAlDispositivoUsb(radice, n);
    if (usb.empty()) {
        Camera esterna;
        esterna.motivo = "nodo senza dispositivo USB: esterna";
        return esterna;
    }
    for (const auto& c : elencaCamereUsb(radice))
        if (c.cartella == usb) return c;
    // Dispositivo non elencato (nessuna interfaccia di classe Video, o non sotto bus/usb/devices): si classifica da solo,
    // senza la rifinitura fra due camere.
    namespace fs = detail::fs;
    const fs::path base = radice.empty() ? fs::path("/sys") : fs::path(radice);
    Camera c = detail::classificaDispositivo(
        usb, {detail::leggi(base / "class" / "video4linux" / n / "name"), detail::leggi(fs::path(usb) / "product")});
    return c;
}

}  // namespace versousb
}  // namespace chuwi

#endif  // CHUWI_VERSO_USB_H_
