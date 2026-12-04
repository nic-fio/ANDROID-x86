#include "Sensori.h"

#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace fs = std::filesystem;

namespace chuwi::sensori {

namespace {

// Prima riga del file, senza spazi ai bordi; false se non si apre.
bool leggiFile(const std::string& percorso, std::string* fuori) {
    std::ifstream f(percorso);
    if (!f) return false;
    std::string s;
    std::getline(f, s);
    size_t a = s.find_first_not_of(" \t\r\n");
    size_t b = s.find_last_not_of(" \t\r\n");
    *fuori = a == std::string::npos ? "" : s.substr(a, b - a + 1);
    return true;
}

bool leggiNumero(const std::string& percorso, double* fuori) {
    std::string s;
    if (!leggiFile(percorso, &s) || s.empty()) return false;
    char* fine = nullptr;
    double v = strtod(s.c_str(), &fine);
    if (fine == s.c_str()) return false;
    *fuori = v;
    return true;
}

bool esiste(const std::string& percorso) {
    std::error_code ec;
    return fs::exists(percorso, ec);
}

// Modalias dell'antenato (usb|i2c|platform) piu' vicino al dispositivo IIO: e' quello che udev usa
// per `$attr{modalias}` in 60-sensor.rules (SUBSYSTEMS=="usb|i2c|platform").
std::string modaliasAntenato(const fs::path& dispositivo, const std::string& radice) {
    std::error_code ec;
    fs::path p = fs::canonical(dispositivo, ec);
    if (ec) return "";
    const fs::path limite = fs::path(radice.empty() ? "/" : radice) / "sys" / "devices";
    while (p.has_parent_path() && p != p.parent_path()) {
        p = p.parent_path();
        if (p.string().size() < limite.string().size()) break;
        fs::path sub = p / "subsystem";
        if (fs::is_symlink(sub, ec)) {
            std::string bus = fs::read_symlink(sub, ec).filename().string();
            if (bus == "usb" || bus == "i2c" || bus == "platform") {
                std::string mod;
                if (leggiFile((p / "modalias").string(), &mod)) return mod;
                return "";
            }
        }
    }
    return "";
}

// "a, b, c; ..." dal primo file esistente della lista.
bool matriceKernel(const std::string& dir, const std::vector<std::string>& nomi, Matrice* m, std::string* quale) {
    for (const auto& n : nomi) {
        std::string testo;
        if (leggiFile(dir + "/" + n, &testo) && !testo.empty() && Matrice::analizza(testo, m)) {
            *quale = n;
            return true;
        }
    }
    return false;
}

struct Candidato {
    std::string dir, nome, label, dispositivo;
    int indice = 0;
    bool base = false;  // accelerometro nella base (non nello schermo): non serve alla rotazione
    Matrice montaggio;
    std::string origine = "predefinita (identita')";
    bool haMatrice = false;
};

// Scale/offset di un canale vettoriale: per asse, altrimenti comuni.
void leggiScalaOffset(const std::string& dir, const std::string& prefisso, SensoreDescr* s) {
    static const char* assi[3] = {"x", "y", "z"};
    for (int i = 0; i < 3; i++) {
        double v;
        if (leggiNumero(dir + "/" + prefisso + "_" + assi[i] + "_scale", &v) ||
            leggiNumero(dir + "/" + prefisso + "_scale", &v))
            s->scala[i] = v;
        if (leggiNumero(dir + "/" + prefisso + "_" + assi[i] + "_offset", &v) ||
            leggiNumero(dir + "/" + prefisso + "_offset", &v))
            s->offset[i] = v;
    }
}

bool haTreAssi(const std::string& dir, const std::string& prefisso) {
    return esiste(dir + "/" + prefisso + "_x_raw") && esiste(dir + "/" + prefisso + "_y_raw") &&
           esiste(dir + "/" + prefisso + "_z_raw");
}

void dire(std::vector<std::string>* diario, const std::string& riga) {
    if (diario) diario->push_back(riga);
}

}  // namespace

std::vector<SensoreDescr> trovaSensori(const std::string& radice, const Hwdb& hwdb, const Proprieta& prop,
                                       std::vector<std::string>* diario) {
    const std::string base = radice.empty() || radice == "/" ? "" : radice;
    std::string dmi;
    leggiFile(base + "/sys/class/dmi/id/modalias", &dmi);
    dire(diario, "DMI: " + (dmi.empty() ? std::string("(assente)") : dmi));
    const bool usaHwdb = prop.leggi(kPropHwdb, "1") != "0";

    // 1. Elenco ordinato dei dispositivi IIO.
    std::vector<Candidato> cand;
    std::error_code ec;
    for (const auto& e : fs::directory_iterator(base + "/sys/bus/iio/devices", ec)) {
        std::string n = e.path().filename().string();
        if (n.rfind("iio:device", 0) != 0) continue;
        Candidato c;
        c.dir = e.path().string();
        c.dispositivo = n;
        c.indice = atoi(n.c_str() + 10);
        leggiFile(c.dir + "/name", &c.nome);
        leggiFile(c.dir + "/label", &c.label);
        cand.push_back(c);
    }
    std::sort(cand.begin(), cand.end(), [](const Candidato& a, const Candidato& b) { return a.indice < b.indice; });

    std::vector<SensoreDescr> acc, gir, luce;
    for (auto& c : cand) {
        const bool conAcc = haTreAssi(c.dir, "in_accel");
        const bool conGir = haTreAssi(c.dir, "in_anglvel");
        const bool conLuce = esiste(c.dir + "/in_illuminance_input") || esiste(c.dir + "/in_illuminance_raw");
        if (!conAcc && !conGir && !conLuce) continue;
        dire(diario, "IIO " + c.dispositivo + " nome=" + c.nome + (c.label.empty() ? "" : " label=" + c.label) +
                         (conAcc ? " [accel]" : "") + (conGir ? " [giro]" : "") + (conLuce ? " [luce]" : ""));

        // 2. Matrice di montaggio: hwdb, poi kernel, poi identita'.
        if (conAcc || conGir) {
            std::string modalias = modaliasAntenato(c.dir, base);
            std::string chiave = "sensor:" + (c.label.empty() ? std::string() : c.label + ":") + "modalias:" +
                                 modalias + ":" + dmi;
            if (usaHwdb) {
                auto p = hwdb.cerca(chiave);
                auto loc = p.find("ACCEL_LOCATION");
                if (loc != p.end() && loc->second == "base") c.base = true;
                auto mm = p.find("ACCEL_MOUNT_MATRIX");
                Matrice m;
                if (mm != p.end() && Matrice::analizza(mm->second, &m)) {
                    c.montaggio = m;
                    c.haMatrice = true;
                    c.origine = "hwdb (" + chiave + ")";
                } else if (mm != p.end()) {
                    dire(diario, "  hwdb: ACCEL_MOUNT_MATRIX non valida: " + mm->second);
                }
                if (!c.haMatrice) dire(diario, "  hwdb: nessuna voce per " + chiave);
            }
            if (!c.haMatrice) {
                Matrice m;
                std::string quale;
                if (matriceKernel(c.dir, {"in_accel_mount_matrix", "in_anglvel_mount_matrix", "in_mount_matrix"}, &m,
                                  &quale)) {
                    c.montaggio = m;
                    c.haMatrice = true;
                    c.origine = "kernel (" + quale + ")";
                }
            }
            if (c.label.find("base") != std::string::npos) c.base = true;
            dire(diario, "  matrice: " + c.montaggio.testo() + " da " + c.origine + (c.base ? " [base: scartato]" : ""));
        }

        auto riempiVec3 = [&](SensoreDescr& s, const std::string& pre) {
            static const char* assi[3] = {"x", "y", "z"};
            s.nome = c.nome.empty() ? c.dispositivo : c.nome;
            s.dispositivo = c.dispositivo;
            for (int i = 0; i < 3; i++) s.raw[i] = c.dir + "/" + pre + "_" + assi[i] + "_raw";
            leggiScalaOffset(c.dir, pre, &s);
            s.montaggio = c.montaggio;
            s.origineMontaggio = c.origine;
        };
        if (conAcc && !c.base) {
            SensoreDescr s;
            s.tipo = Tipo::Accelerometro;
            riempiVec3(s, "in_accel");
            // Chi si dichiara "accel-display" passa avanti agli altri (2-in-1 con due accelerometri).
            if (c.label == "accel-display") acc.insert(acc.begin(), s);
            else acc.push_back(s);
        }
        if (conGir && !c.base) {
            SensoreDescr s;
            s.tipo = Tipo::Giroscopio;
            riempiVec3(s, "in_anglvel");
            if (c.haMatrice) s.origineMontaggio = c.origine;
            else s.origineMontaggio = "";  // da ereditare dall'accelerometro, vedi sotto
            gir.push_back(s);
        }
        if (conLuce) {
            SensoreDescr s;
            s.tipo = Tipo::Luce;
            s.nome = c.nome.empty() ? c.dispositivo : c.nome;
            s.dispositivo = c.dispositivo;
            if (esiste(c.dir + "/in_illuminance_input")) {
                s.fileLuce = c.dir + "/in_illuminance_input";
                s.luceInLux = true;
            } else {
                s.fileLuce = c.dir + "/in_illuminance_raw";
                double v;
                if (leggiNumero(c.dir + "/in_illuminance_scale", &v)) s.scalaLuce = v;
                if (leggiNumero(c.dir + "/in_illuminance_offset", &v)) s.offsetLuce = v;
            }
            luce.push_back(s);
        }
    }

    // 3. Simulazione (solo build debuggable): sostituisce l'accelerometro vero.
    if (prop.leggi("ro.debuggable", "0") == "1" && prop.leggi(kPropProvaAttiva, "0") == "1") {
        SensoreDescr s;
        s.tipo = Tipo::Accelerometro;
        s.nome = "chuwi-prova";
        s.dispositivo = "simulato";
        s.simulato = true;
        s.origineMontaggio = "simulato (identita')";
        acc.clear();
        acc.push_back(s);
        dire(diario, "accelerometro SIMULATO (valori da " + std::string(kPropProva) + ")");
    }

    std::vector<SensoreDescr> r;
    if (!acc.empty()) r.push_back(acc.front());
    if (!gir.empty()) {
        SensoreDescr g = gir.front();
        if (g.origineMontaggio.empty()) {
            if (!r.empty() && r.front().dispositivo != g.dispositivo) {
                g.montaggio = r.front().montaggio;
                g.origineMontaggio = "ereditata dall'accelerometro: " + r.front().origineMontaggio;
            } else {
                g.origineMontaggio = "predefinita (identita')";
            }
        }
        r.push_back(g);
    }
    if (!luce.empty()) r.push_back(luce.front());
    dire(diario, "sensori esposti: " + std::to_string(r.size()));
    return r;
}

int rotazioneSchermo(const Proprieta& prop, const std::function<int()>& daDrm, std::string* origine) {
    auto gradi = [](const std::string& s, int* g) {
        if (s == "0") *g = 0;
        else if (s == "90" || s == "ORIENTATION_90") *g = 90;
        else if (s == "180" || s == "ORIENTATION_180") *g = 180;
        else if (s == "270" || s == "ORIENTATION_270") *g = 270;
        else if (s == "ORIENTATION_0") *g = 0;
        else return false;
        return true;
    };
    int g = 0;
    std::string forzata = prop.leggi(kPropSchermo, "auto");
    if (forzata != "auto" && forzata != "" && gradi(forzata, &g)) {
        if (origine) *origine = std::string("proprieta' ") + kPropSchermo;
        return g;
    }
    if (prop.leggi("debug.sf.ignore_hwc_physical_display_orientation", "0") == "1" &&
        gradi(prop.leggi("ro.surface_flinger.primary_display_orientation", "ORIENTATION_0"), &g)) {
        if (origine) *origine = "ro.surface_flinger.primary_display_orientation (SurfaceFlinger ignora il kernel)";
        return g;
    }
    g = daDrm ? daDrm() : 0;
    if (origine) *origine = "panel orientation del connettore DRM";
    return g;
}

Matrice matriceFinale(const SensoreDescr& s, const Proprieta& prop, int rotazione, std::string* origine) {
    Matrice m;
    std::string desc;
    std::string t = prop.leggi(kPropMatriceFinale, "");
    if (!t.empty() && Matrice::analizza(t, &m)) {
        desc = std::string("proprieta' ") + kPropMatriceFinale;
    } else {
        Matrice mont = s.montaggio;
        std::string orig = s.origineMontaggio;
        if (!s.simulato && s.tipo != Tipo::Luce) {
            t = prop.leggi(kPropMatrice, "");
            Matrice p;
            if (!t.empty() && Matrice::analizza(t, &p)) {
                mont = p;
                orig = std::string("proprieta' ") + kPropMatrice;
            }
        }
        // Accelerometro e giroscopio IIO veri: la matrice di montaggio (hwdb, kernel, proprieta', identita')
        // e' nella convenzione di Linux/systemd; prima di ruotare per il pannello si passa a quella di Android.
        // Luce e sensori simulati (gia' nel riferimento del pannello, convenzione Android) non si convertono.
        const bool daConvertire = !s.simulato && s.tipo != Tipo::Luce;
        m = Matrice::daPannelloANaturale(rotazione);
        if (daConvertire) m = m.per(Matrice::daLinuxAdAndroid());
        m = m.per(mont);
        desc = "montaggio: " + orig + (daConvertire ? " (convenzione Linux -> Android)" : "") + "; rotazione schermo " +
               std::to_string(rotazione);
    }
    const std::string extra = prop.leggi(kPropCorrezione, "0");
    if (extra == "90" || extra == "180" || extra == "270") {
        m = Matrice::daPannelloANaturale(atoi(extra.c_str())).per(m);
        desc += "; correzione " + extra;
    }
    if (origine) *origine = desc;
    return m;
}

}  // namespace chuwi::sensori
