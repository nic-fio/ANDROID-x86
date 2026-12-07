// Prova della logica dell'HAL sensori (hwdb, matrici, rilevamento IIO, rotazione dello schermo)
// fuori da Android: costruisce finti /sys in una cartella temporanea. Si compila e si lancia con
// prova/logica.sh. Argomento: cartella dei file hwdb (dati/: 60-sensor.hwdb di systemd e i nostri, come
// installati nell'immagine in /vendor/etc/chuwi-sensori/).
// I valori del Chuwi Hi10 X1 sono quelli letti sul tablet vero (Debian, 2026-12-03).
#include <sys/stat.h>
#include <unistd.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>

#include "../src/logica/Lettore.h"
#include "../src/logica/Sensori.h"

namespace fs = std::filesystem;
using namespace chuwi::sensori;

static int g_prove = 0, g_errori = 0;
#define CHECK(cond, ...)                                              \
    do {                                                              \
        g_prove++;                                                    \
        if (!(cond)) {                                                \
            g_errori++;                                               \
            printf("  ERRORE %s:%d: %s -- ", __FILE__, __LINE__, #cond); \
            printf(__VA_ARGS__);                                      \
            printf("\n");                                             \
        }                                                             \
    } while (0)

struct ProprietaFinte : Proprieta {
    std::map<std::string, std::string> m;
    std::string leggi(const std::string& n, const std::string& d = "") const override {
        auto i = m.find(n);
        return i == m.end() ? d : i->second;
    }
};

static const char* kDmiChuwi =
    "dmi:bvnAmericanMegatrendsInternational,LLC.:bvrSA10C.N1195.24071902.014:bd09/20/2024:br5.25:efr1.2:"
    "svnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:pnHi10X1:pvrDefaultstring:rvnDefaultstring:"
    "rnDefaultstring:rvrDefaultstring:cvnDefaultstring:ct30:cvrDefaultstring:skuDefaultstring:pfaDefaultstring:";
// Chuwi Hi10 Max con Core Ultra 5, scheda CW132M V2 (registro dell'HAL sul tablet di un amico, 2026-12-06).
static const char* kDmiMaxV2 =
    "dmi:bvnAmericanMegatrendsInternational,LLC.:bvrCW132M.V01.13.:bd06/04/2026:br1.13:efr2.16:"
    "svnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:pnHi10Max:pvrV1:rvnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:"
    "rnCW132M:rvrV2:cvnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:ct31:cvrV0:skuV2112TBINL516GOBMSOPTCFCWP2:pfaCHUWITabletSerial:";
// Hi10 Max con un'altra scheda o revisione (per esempio la prima, con N100): resta la voce di systemd.
static const char* kDmiMaxAltraScheda =
    "dmi:bvnAmericanMegatrendsInternational,LLC.:bvrXX.1:bd01/01/2025:br1.0:efr1.0:"
    "svnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:pnHi10Max:pvrV1:rvnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:"
    "rnCW132M:rvrV1:cvnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:ct31:cvrV0:skuX:pfaCHUWITabletSerial:";
static const char* kDmiMaxSenzaScheda =
    "dmi:bvnAmericanMegatrendsInternational,LLC.:bvrXX.1:bd01/01/2025:br1.0:efr1.0:"
    "svnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:pnHi10Max:pvrV1:rvnCHUWIInnovationAndTechnology(ShenZhen)co.,Ltd:"
    "rnDefaultstring:rvrDefaultstring:cvnDefaultstring:ct31:cvrV0:skuX:pfaCHUWITabletSerial:";
static const char* kDmiAltro =
    "dmi:bvnAcme:bvr1.0:bd01/01/2024:br1.0:svnAcmeCorp:pnTabletino:pvr1:rvnAcme:rnBoard:rvr1:cvnAcme:ct31:cvr1:";

static void scrivi(const fs::path& p, const std::string& t) {
    fs::create_directories(p.parent_path());
    std::ofstream(p) << t << "\n";
}

// Finto /sys. Un dispositivo IIO sta in devices/<antenato>/iio:deviceN; l'antenato ha `subsystem`
// (link a .../bus/<bus>) e `modalias`.
struct FintoSys {
    fs::path radice;
    FintoSys() {
        char modello[] = "/tmp/chuwi-sensori-prova-XXXXXX";
        radice = mkdtemp(modello);
        fs::create_directories(radice / "sys/bus/iio/devices");
        fs::create_directories(radice / "sys/devices");
    }
    ~FintoSys() { std::error_code ec; fs::remove_all(radice, ec); }
    void dmi(const std::string& m) { scrivi(radice / "sys/class/dmi/id/modalias", m); }
    // Crea l'antenato e il dispositivo; ritorna la cartella del dispositivo (da riempire di attributi).
    fs::path dispositivo(int n, const std::string& antenato, const std::string& bus, const std::string& modalias,
                         const std::string& nome) {
        fs::path ant = radice / "sys/devices" / antenato;
        fs::create_directories(ant);
        fs::create_directories(radice / "sys/bus" / bus);
        std::error_code ec;
        fs::create_directory_symlink(radice / "sys/bus" / bus, ant / "subsystem", ec);
        if (!modalias.empty()) scrivi(ant / "modalias", modalias);
        fs::path d = ant / ("iio:device" + std::to_string(n));
        fs::create_directories(d);
        scrivi(d / "name", nome);
        fs::create_directory_symlink(d, radice / "sys/bus/iio/devices" / ("iio:device" + std::to_string(n)), ec);
        return d;
    }
};

static void accel3(const fs::path& d, int x, int y, int z, const std::string& scala, const std::string& pre = "in_accel") {
    scrivi(d / (pre + "_x_raw"), std::to_string(x));
    scrivi(d / (pre + "_y_raw"), std::to_string(y));
    scrivi(d / (pre + "_z_raw"), std::to_string(z));
    if (!scala.empty()) scrivi(d / (pre + "_scale"), scala);
}

static bool vicino(double a, double b, double tol = 1e-3) { return std::fabs(a - b) < tol; }
static const SensoreDescr* trova(const std::vector<SensoreDescr>& v, Tipo t) {
    for (auto& s : v) if (s.tipo == t) return &s;
    return nullptr;
}
static std::function<int()> drm(int g) { return [g]() { return g; }; }

int main(int argc, char** argv) {
    if (argc < 2) { fprintf(stderr, "uso: %s <cartella dei file hwdb>\n", argv[0]); return 2; }
    const std::string cartellaDati = argv[1];
    Hwdb hwdb;  // come l'HAL: tutti i *.hwdb della cartella, in ordine di nome
    if (hwdb.caricaCartella(cartellaDati) < 2) { fprintf(stderr, "hwdb illeggibili in: %s\n", argv[1]); return 2; }
    Hwdb hwdbSystemd;  // solo la tabella di systemd, per confronto
    if (!hwdbSystemd.caricaFile(cartellaDati + "/60-sensor.hwdb")) { fprintf(stderr, "manca 60-sensor.hwdb\n"); return 2; }
    ProprietaFinte prop;
    prop.m["ro.debuggable"] = "0";

    printf("[1] matrici e analisi del testo\n");
    {
        Matrice m;
        CHECK(Matrice::analizza("0, 1, 0; -1, 0, 0; 0, 0, 1", &m), "formato hwdb");
        CHECK(m.testo() == "0, 1, 0; -1, 0, 0; 0, 0, 1", "ricomposta: %s", m.testo().c_str());
        CHECK(Matrice::analizza("1 0 0 0 1 0 0 0 1", &m) && m == Matrice::identita(), "senza virgole");
        CHECK(!Matrice::analizza("1, 0, 0; 0, 1, 0", &m), "8 numeri");
        CHECK(!Matrice::analizza("1, 0, 0; 0, 1, 0; 0, 0, 1; 5", &m), "10 numeri");
        CHECK(!Matrice::analizza("a, b, c", &m), "non numeri");
        CHECK(Matrice::analizza("0.707, -0.707, 0; 0.707, 0.707, 0; 0, 0, 1", &m), "decimali");
        // 90: x_nat = -y_pan, y_nat = x_pan
        Vec3 v = Matrice::daPannelloANaturale(90).applica({1, 2, 3});
        CHECK(vicino(v.x, -2) && vicino(v.y, 1) && vicino(v.z, 3), "rot90 -> %g %g %g", v.x, v.y, v.z);
        v = Matrice::daPannelloANaturale(270).applica({1, 2, 3});
        CHECK(vicino(v.x, 2) && vicino(v.y, -1) && vicino(v.z, 3), "rot270 -> %g %g %g", v.x, v.y, v.z);
        v = Matrice::daPannelloANaturale(180).applica({1, 2, 3});
        CHECK(vicino(v.x, -1) && vicino(v.y, -2) && vicino(v.z, 3), "rot180 -> %g %g %g", v.x, v.y, v.z);
        CHECK(Matrice::daPannelloANaturale(90).per(Matrice::daPannelloANaturale(270)) == Matrice::identita(), "90*270=id");
        CHECK(Matrice::daPannelloANaturale(90).per(Matrice::daPannelloANaturale(90)) == Matrice::daPannelloANaturale(180), "90*90=180");
        CHECK(Matrice::daPannelloANaturale(-90) == Matrice::daPannelloANaturale(270), "-90=270");
        CHECK(Matrice::daLinuxAdAndroid().testo() == "-1, 0, 0; 0, -1, 0; 0, 0, 1", "Linux->Android: %s",
              Matrice::daLinuxAdAndroid().testo().c_str());
        CHECK(Matrice::daLinuxAdAndroid().per(Matrice::daLinuxAdAndroid()) == Matrice::identita(), "C*C=id");
        CHECK(Matrice::daLinuxAdAndroid() == Matrice::daPannelloANaturale(180), "C = rotazione di 180");
    }

    printf("[2] lettore hwdb\n");
    {
        Hwdb h;
        h.caricaTesto(
            "# commento\n"
            "sensor:modalias:acpi:AAA:*:dmi:*:svnX:*    # primo, senza proprieta'\n"
            "\n"
            "sensor:modalias:acpi:BBB:*:dmi:*:svnX:*\n"
            " ACCEL_MOUNT_MATRIX=0, 1, 0; 1, 0, 0; 0, 0, 1\n"
            " ACCEL_LOCATION=base\n"
            "\n"
            "sensor:modalias:acpi:CCC:*:dmi:*\n"
            " ACCEL_MOUNT_MATRIX=-1, 0, 0; 0, -1, 0; 0, 0, 1\n"
            "sensor:modalias:acpi:CCC:*:dmi:*:svnY:*\n"
            " ACCEL_MOUNT_MATRIX=1, 0, 0; 0, 1, 0; 0, 0, -1\n");
        auto p = h.cerca("sensor:modalias:acpi:BBB:BBB::dmi:bvn:svnX:pn:");
        CHECK(p["ACCEL_MOUNT_MATRIX"] == "0, 1, 0; 1, 0, 0; 0, 0, 1", "BBB: %s", p["ACCEL_MOUNT_MATRIX"].c_str());
        CHECK(p["ACCEL_LOCATION"] == "base", "location");
        CHECK(h.cerca("sensor:modalias:acpi:AAA:AAA::dmi:x:svnX:").empty(), "AAA senza proprieta'");
        p = h.cerca("sensor:modalias:acpi:CCC:C::dmi:bvn:svnY:pn:");
        CHECK(p["ACCEL_MOUNT_MATRIX"] == "1, 0, 0; 0, 1, 0; 0, 0, -1", "vince il piu' tardi: %s", p["ACCEL_MOUNT_MATRIX"].c_str());
        p = h.cerca("sensor:modalias:acpi:CCC:C::dmi:bvn:svnZ:pn:");
        CHECK(p["ACCEL_MOUNT_MATRIX"] == "-1, 0, 0; 0, -1, 0; 0, 0, 1", "solo il primo: %s", p["ACCEL_MOUNT_MATRIX"].c_str());
        CHECK(h.cerca("niente").empty(), "nessuna corrispondenza");
        // il file vero
        CHECK(hwdb.record() > 100, "record caricati: %zu", hwdb.record());
        auto q = hwdb.cerca(std::string("sensor:modalias:acpi:NSA2513:NSA2513::") + kDmiChuwi);
        CHECK(q["ACCEL_MOUNT_MATRIX"] == "0, 1, 0; -1, 0, 0; 0, 0, 1", "Chuwi: %s", q["ACCEL_MOUNT_MATRIX"].c_str());
        q = hwdb.cerca("sensor:modalias:acpi:BOSC0200:BOSC0200::dmi:bvnX:bvr1:svnAcer:pnX:rnBali:rvr:");
        CHECK(q["ACCEL_MOUNT_MATRIX"] == "0, 1, 0; 1, 0, 0; 0, 0, 1", "Acer Bali: %s", q["ACCEL_MOUNT_MATRIX"].c_str());
    }

    printf("[3] Chuwi Hi10 X1 (da217 su i2c/ACPI, voce hwdb)\n");
    {
        FintoSys s;
        s.dmi(kDmiChuwi);
        auto d = s.dispositivo(0, "pci0000:00/0000:00:19.1/i2c_designware.6/i2c-6/i2c-NSA2513:00", "i2c",
                               "acpi:NSA2513:NSA2513:", "da217");
        accel3(d, 229, -305, 3857, "0.002395019");
        std::vector<std::string> diario;
        auto v = trovaSensori(s.radice, hwdb, prop, &diario);
        for (auto& r : diario) printf("    | %s\n", r.c_str());
        CHECK(v.size() == 1, "un solo sensore: %zu", v.size());
        const SensoreDescr* a = trova(v, Tipo::Accelerometro);
        CHECK(a && a->nome == "da217", "nome");
        if (a) {
            CHECK(a->montaggio.testo() == "0, 1, 0; -1, 0, 0; 0, 0, 1", "montaggio %s", a->montaggio.testo().c_str());
            CHECK(a->origineMontaggio.find("hwdb") == 0, "origine %s", a->origineMontaggio.c_str());
            CHECK(vicino(a->scala[0], 0.002395019, 1e-9), "scala");
            Lettore l(*a, prop);
            Vec3 raw;
            CHECK(l.leggiVettore(&raw), "lettura");
            CHECK(vicino(raw.x, 229 * 0.002395019) && vicino(raw.y, -305 * 0.002395019) && vicino(raw.z, 3857 * 0.002395019),
                  "valori %g %g %g", raw.x, raw.y, raw.z);
            std::string orig;
            // Schermo ruotato di 90 (RIGHT_UP, come Debian: video=DSI-1:panel_orientation=right_side_up):
            // R(90) * M = identita', resta la conversione Linux -> Android: diag(-1, -1, 1) (misura sul Chuwi vero).
            Matrice mf = matriceFinale(*a, prop, 90, &orig);
            CHECK(mf.testo() == "-1, 0, 0; 0, -1, 0; 0, 0, 1", "con schermo 90 la matrice totale e' diag(-1,-1,1): %s",
                  mf.testo().c_str());
            Vec3 n = mf.applica(raw);
            CHECK(vicino(n.x, -raw.x) && vicino(n.y, -raw.y) && vicino(n.z, 9.237, 0.01), "naturale %g %g %g", n.x, n.y, n.z);
            // Misura sul Chuwi vero (scala 0,002395): dritto y = -4000 -> Android y = +g; ruotato in senso
            // orario x = +4000 -> Android x = -g; piatto z = +3880 -> z = +g.
            n = mf.applica({0, -4000 * 0.002395019, 0});
            CHECK(vicino(n.x, 0) && vicino(n.y, 9.58, 0.01), "dritto -> y=+g: %g %g", n.x, n.y);
            n = mf.applica({4000 * 0.002395019, 0, 0});
            CHECK(vicino(n.x, -9.58, 0.01) && vicino(n.y, 0), "orario -> x=-g: %g %g", n.x, n.y);
            n = mf.applica({0, 0, 3880 * 0.002395019});
            CHECK(vicino(n.z, 9.29, 0.01), "piatto -> z=+g: %g", n.z);
            // Schermo non ruotato: matrice di systemd (riferimento del pannello) e poi conversione Linux -> Android
            mf = matriceFinale(*a, prop, 0, &orig);
            CHECK(mf.testo() == "0, -1, 0; 1, 0, 0; 0, 0, 1", "con schermo 0: %s", mf.testo().c_str());
            // Correzioni da proprieta'
            ProprietaFinte p2 = prop;
            p2.m[kPropMatrice] = "1, 0, 0; 0, 1, 0; 0, 0, 1";
            mf = matriceFinale(*a, p2, 90, &orig);
            CHECK(mf == Matrice::daPannelloANaturale(90).per(Matrice::daLinuxAdAndroid()), "override matrice: %s",
                  mf.testo().c_str());
            CHECK(orig.find(kPropMatrice) != std::string::npos, "origine override: %s", orig.c_str());
            p2.m[kPropMatriceFinale] = "-1, 0, 0; 0, -1, 0; 0, 0, 1";
            mf = matriceFinale(*a, p2, 90, &orig);
            CHECK(mf.testo() == "-1, 0, 0; 0, -1, 0; 0, 0, 1", "override finale: %s", mf.testo().c_str());
            p2.m[kPropMatriceFinale] = "rotta";
            mf = matriceFinale(*a, p2, 90, &orig);
            CHECK(mf == Matrice::daPannelloANaturale(90).per(Matrice::daLinuxAdAndroid()), "override finale non valido ignorato");
            // correzione finale (ultima, sopra a tutto): R(90) * diag(-1,-1,1), (g,0,0) -> (0,-g,0)
            ProprietaFinte p4 = prop;
            p4.m[kPropCorrezione] = "90";
            mf = matriceFinale(*a, p4, 90, &orig);
            CHECK(mf == Matrice::daPannelloANaturale(90).per(Matrice::daLinuxAdAndroid()), "correzione 90: %s",
                  mf.testo().c_str());
            Vec3 c = mf.applica({9.81, 0, 0});
            CHECK(vicino(c.x, 0) && vicino(c.y, -9.81), "(g,0,0) -> (0,-g,0): %g %g", c.x, c.y);
            CHECK(orig.find("correzione 90") != std::string::npos, "origine: %s", orig.c_str());
            p4.m[kPropCorrezione] = "45";
            CHECK(matriceFinale(*a, p4, 90, &orig) == Matrice::daLinuxAdAndroid(), "correzione non valida ignorata");
            // hwdb spento da proprieta': identita' del sensore
            ProprietaFinte p3 = prop;
            p3.m[kPropHwdb] = "0";
            auto v3 = trovaSensori(s.radice, hwdb, p3, nullptr);
            CHECK(v3.size() == 1 && v3[0].montaggio == Matrice::identita(), "hwdb spenta");
        }
    }

    printf("[4] stesso sensore su un altro portatile (nessuna voce hwdb) -> identita'\n");
    {
        FintoSys s;
        s.dmi(kDmiAltro);
        auto d = s.dispositivo(0, "pci0000:00/i2c-9/i2c-NSA2513:00", "i2c", "acpi:NSA2513:NSA2513:", "da217");
        accel3(d, 0, 4096, 0, "0.0023");
        auto v = trovaSensori(s.radice, hwdb, prop, nullptr);
        CHECK(v.size() == 1 && v[0].montaggio == Matrice::identita(), "identita'");
        CHECK(!v.empty() && v[0].origineMontaggio.find("predefinita") == 0, "origine %s", v.empty() ? "" : v[0].origineMontaggio.c_str());
    }

    printf("[5] matrice del kernel; la voce hwdb ha la precedenza\n");
    {
        FintoSys s;
        s.dmi(kDmiAltro);
        auto d = s.dispositivo(0, "pci0000:00/i2c-3/i2c-BMA250E:00", "i2c", "i2c:bmc150_accel", "bmc150_accel");
        accel3(d, 1, 2, 3, "0.0094");
        scrivi(d / "in_accel_mount_matrix", "0, -1, 0; 1, 0, 0; 0, 0, 1");
        auto v = trovaSensori(s.radice, hwdb, prop, nullptr);
        CHECK(v.size() == 1 && v[0].montaggio.testo() == "0, -1, 0; 1, 0, 0; 0, 0, 1", "matrice kernel");
        CHECK(!v.empty() && v[0].origineMontaggio.find("kernel") == 0, "origine %s", v.empty() ? "" : v[0].origineMontaggio.c_str());

        FintoSys s2;
        s2.dmi(kDmiChuwi);
        auto d2 = s2.dispositivo(0, "pci0000:00/i2c-6/i2c-NSA2513:00", "i2c", "acpi:NSA2513:NSA2513:", "da217");
        accel3(d2, 1, 2, 3, "0.0024");
        scrivi(d2 / "in_mount_matrix", "-1, 0, 0; 0, -1, 0; 0, 0, 1");
        auto v2 = trovaSensori(s2.radice, hwdb, prop, nullptr);
        CHECK(v2.size() == 1 && v2[0].montaggio.testo() == "0, 1, 0; -1, 0, 0; 0, 0, 1", "hwdb prima del kernel: %s",
              v2.empty() ? "" : v2[0].montaggio.testo().c_str());
    }

    printf("[6] 2-in-1 con due accelerometri (display e base)\n");
    {
        FintoSys s;
        s.dmi(kDmiAltro);
        auto b = s.dispositivo(0, "plat/cros-ec-accel.0", "platform", "platform:cros-ec-accel", "cros-ec-accel");
        accel3(b, 1, 1, 1, "0.01");
        scrivi(b / "label", "accel-base");
        auto d = s.dispositivo(1, "plat/cros-ec-accel.1", "platform", "platform:cros-ec-accel", "cros-ec-accel");
        accel3(d, 5, 6, 7, "0.01");
        scrivi(d / "label", "accel-display");
        auto v = trovaSensori(s.radice, hwdb, prop, nullptr);
        CHECK(v.size() == 1 && v[0].dispositivo == "iio:device1", "sceglie il display: %s",
              v.empty() ? "" : v[0].dispositivo.c_str());

        // base dichiarata solo da ACCEL_LOCATION nel hwdb
        Hwdb h;
        h.caricaTesto("sensor:modalias:acpi:BASE:*:dmi:*\n ACCEL_LOCATION=base\n");
        FintoSys s2;
        s2.dmi(kDmiAltro);
        auto b2 = s2.dispositivo(0, "i2c-1/i2c-BASE:00", "i2c", "acpi:BASE:BASE:", "kxcjk1013");
        accel3(b2, 1, 1, 1, "0.01");
        auto v2 = trovaSensori(s2.radice, h, prop, nullptr);
        CHECK(v2.empty(), "accelerometro nella base scartato");
    }

    printf("[7] HID sensor hub: accelerometro, giroscopio e luce su dispositivi separati\n");
    {
        FintoSys s;
        s.dmi(kDmiAltro);
        auto a = s.dispositivo(0, "pci/i2c-1/i2c-INT33D5:00/0018:8087:0AC2.0001/HID-SENSOR-200073.2.auto", "platform",
                               "platform:HID-SENSOR-200073", "accel_3d");
        accel3(a, 10, 20, 30, "", "in_accel");
        scrivi(a / "in_accel_x_scale", "0.5");
        scrivi(a / "in_accel_y_scale", "0.25");
        scrivi(a / "in_accel_z_scale", "0.125");
        scrivi(a / "in_accel_x_offset", "2");
        auto g = s.dispositivo(1, "pci/i2c-1/i2c-INT33D5:00/0018:8087:0AC2.0001/HID-SENSOR-200076.3.auto", "platform",
                               "platform:HID-SENSOR-200076", "gyro_3d");
        accel3(g, 100, 200, 300, "0.001", "in_anglvel");
        auto l = s.dispositivo(2, "pci/i2c-1/i2c-INT33D5:00/0018:8087:0AC2.0001/HID-SENSOR-200041.4.auto", "platform",
                               "platform:HID-SENSOR-200041", "als");
        scrivi(l / "in_illuminance_raw", "250");
        scrivi(l / "in_illuminance_scale", "0.1");
        scrivi(l / "in_illuminance_offset", "5");
        auto v = trovaSensori(s.radice, hwdb, prop, nullptr);
        CHECK(v.size() == 3, "tre sensori: %zu", v.size());
        const SensoreDescr* ac = trova(v, Tipo::Accelerometro);
        const SensoreDescr* gi = trova(v, Tipo::Giroscopio);
        const SensoreDescr* lu = trova(v, Tipo::Luce);
        CHECK(ac && gi && lu, "tutti e tre");
        if (ac) {
            Lettore le(*ac, prop);
            Vec3 r;
            CHECK(le.leggiVettore(&r) && vicino(r.x, (10 + 2) * 0.5) && vicino(r.y, 20 * 0.25) && vicino(r.z, 30 * 0.125),
                  "scala/offset per asse: %g %g %g", r.x, r.y, r.z);
        }
        if (gi) {
            Lettore le(*gi, prop);
            Vec3 r;
            CHECK(le.leggiVettore(&r) && vicino(r.x, 0.1) && vicino(r.y, 0.2) && vicino(r.z, 0.3), "giroscopio %g %g %g", r.x, r.y, r.z);
        }
        if (lu) {
            Lettore le(*lu, prop);
            float lux = 0;
            CHECK(le.leggiLuce(&lux) && vicino(lux, (250 + 5) * 0.1), "luce %g", lux);
        }
        // giroscopio senza matrice propria: eredita quella dell'accelerometro
        scrivi(a / "in_accel_mount_matrix", "0, 1, 0; -1, 0, 0; 0, 0, 1");
        v = trovaSensori(s.radice, hwdb, prop, nullptr);
        gi = trova(v, Tipo::Giroscopio);
        CHECK(gi && gi->montaggio.testo() == "0, 1, 0; -1, 0, 0; 0, 0, 1", "giroscopio eredita: %s",
              gi ? gi->montaggio.testo().c_str() : "");
        CHECK(gi && gi->origineMontaggio.find("ereditata") == 0, "origine %s", gi ? gi->origineMontaggio.c_str() : "");
        // la conversione Linux -> Android vale per giroscopio e accelerometro, non per la luce
        {
            std::string o;
            CHECK(gi && matriceFinale(*gi, prop, 0, &o) == Matrice::daLinuxAdAndroid().per(gi->montaggio),
                  "giroscopio: conversione Linux -> Android");
            CHECK(lu && matriceFinale(*lu, prop, 90, &o) == Matrice::daPannelloANaturale(90).per(lu->montaggio),
                  "luce: nessuna conversione");
        }
        // luce "in lux" gia' pronta
        scrivi(l / "in_illuminance_input", "321.5");
        v = trovaSensori(s.radice, hwdb, prop, nullptr);
        lu = trova(v, Tipo::Luce);
        float lux = 0;
        CHECK(lu && Lettore(*lu, prop).leggiLuce(&lux) && vicino(lux, 321.5), "luce in lux");
    }

    printf("[8] IMU con accelerometro e giroscopio nello stesso dispositivo\n");
    {
        FintoSys s;
        s.dmi(kDmiAltro);
        auto d = s.dispositivo(0, "i2c-1/i2c-BMI0160:00", "i2c", "acpi:BMI0160:", "bmi160");
        accel3(d, 0, 0, 100, "0.1");
        accel3(d, 1, 2, 3, "0.01", "in_anglvel");
        scrivi(d / "in_mount_matrix", "1, 0, 0; 0, -1, 0; 0, 0, -1");
        auto v = trovaSensori(s.radice, hwdb, prop, nullptr);
        CHECK(v.size() == 2, "due sensori");
        auto g = trova(v, Tipo::Giroscopio);
        CHECK(g && g->montaggio.testo() == "1, 0, 0; 0, -1, 0; 0, 0, -1", "stessa matrice");
    }

    printf("[9] nessun sensore / nessuna cartella\n");
    {
        FintoSys s;
        s.dmi(kDmiAltro);
        CHECK(trovaSensori(s.radice, hwdb, prop, nullptr).empty(), "vuota con IIO senza dispositivi");
        CHECK(trovaSensori("/percorso/che/non/esiste", hwdb, prop, nullptr).empty(), "vuota senza /sys");
        // dispositivo IIO senza canali che ci servono (es. termometro)
        auto d = s.dispositivo(0, "i2c-1/i2c-T:00", "i2c", "i2c:lm75", "lm75");
        scrivi(d / "in_temp_input", "21000");
        CHECK(trovaSensori(s.radice, hwdb, prop, nullptr).empty(), "termometro ignorato");
    }

    printf("[10] rotazione dello schermo\n");
    {
        std::string o;
        ProprietaFinte p;
        CHECK(rotazioneSchermo(p, drm(0), &o) == 0, "predefinita 0");
        CHECK(rotazioneSchermo(p, drm(90), &o) == 90, "dal kernel (DRM) 90: %s", o.c_str());
        p.m["ro.surface_flinger.primary_display_orientation"] = "ORIENTATION_270";
        CHECK(rotazioneSchermo(p, drm(90), &o) == 90, "proprieta' SF ignorata se SF non ignora il kernel");
        p.m["debug.sf.ignore_hwc_physical_display_orientation"] = "1";
        CHECK(rotazioneSchermo(p, drm(90), &o) == 270, "SF ignora il kernel: vale la proprieta' (%s)", o.c_str());
        p.m[kPropSchermo] = "180";
        CHECK(rotazioneSchermo(p, drm(90), &o) == 180, "forzata 180");
        p.m[kPropSchermo] = "auto";
        CHECK(rotazioneSchermo(p, drm(90), &o) == 270, "auto");
        p.m[kPropSchermo] = "x";
        CHECK(rotazioneSchermo(p, drm(0), &o) == 270, "valore non valido ignorato");
        ProprietaFinte q;
        q.m["debug.sf.ignore_hwc_physical_display_orientation"] = "1";
        q.m["ro.surface_flinger.primary_display_orientation"] = "ORIENTATION_90";
        CHECK(rotazioneSchermo(q, drm(0), &o) == 90, "ripiego di chuwi-schermo-scelta");
        q.m["debug.sf.ignore_hwc_physical_display_orientation"] = "0";
        q.m["ro.surface_flinger.primary_display_orientation"] = "ORIENTATION_0";
        CHECK(rotazioneSchermo(q, drm(90), &o) == 90, "kernel dichiara, SF usa il kernel (2-J)");
    }

    printf("[11] accelerometro simulato (solo build debuggable)\n");
    {
        FintoSys s;
        s.dmi(kDmiAltro);
        ProprietaFinte p;
        p.m[kPropProvaAttiva] = "1";
        CHECK(trovaSensori(s.radice, hwdb, p, nullptr).empty(), "ro.debuggable assente: niente simulato");
        p.m["ro.debuggable"] = "1";
        auto v = trovaSensori(s.radice, hwdb, p, nullptr);
        CHECK(v.size() == 1 && v[0].simulato, "simulato presente");
        if (!v.empty()) {
            Lettore l(v[0], p);
            Vec3 r;
            CHECK(l.leggiVettore(&r) && vicino(r.z, 9.81), "predefinito 0,0,9.81");
            p.m[kPropProva] = "9.81, 0, 0";
            CHECK(l.leggiVettore(&r) && vicino(r.x, 9.81) && vicino(r.z, 0), "letto dalla proprieta'");
            p.m[kPropProva] = "storto";
            CHECK(!l.leggiVettore(&r), "valore storto rifiutato");
            p.m[kPropSchermo] = "90";
            std::string o;
            Matrice mf = matriceFinale(v[0], p, rotazioneSchermo(p, drm(0), &o), &o);
            Vec3 n = mf.applica({9.81, 0, 0});  // pannello: x. Schermo 90: x_nat = -y_pan, y_nat = x_pan
            CHECK(vicino(n.x, 0) && vicino(n.y, 9.81), "simulato con schermo 90: %g %g", n.x, n.y);
        }
    }

    printf("[12] Chuwi Hi10 Max (mxc4005, ACPI MXC6655): scheda CW132M V2 ruotata di 180 gradi rispetto a systemd\n");
    {
        // Cartella dei dati: piu' file, in ordine di nome, i successivi vincono; si ignora cio' che non e' *.hwdb.
        {
            FintoSys t;
            fs::path c = t.radice / "hwdb";
            scrivi(c / "70-ultimo.hwdb", "sensor:modalias:x:*\n ACCEL_MOUNT_MATRIX=1, 0, 0; 0, 1, 0; 0, 0, 1\n");
            scrivi(c / "10-primo.hwdb", "sensor:modalias:x:*\n ACCEL_MOUNT_MATRIX=-1, 0, 0; 0, -1, 0; 0, 0, 1\n ACCEL_LOCATION=base\n");
            scrivi(c / "50-nota.txt", "sensor:modalias:x:*\n ACCEL_MOUNT_MATRIX=0, 1, 0; 1, 0, 0; 0, 0, 1\n");
            Hwdb h;
            CHECK(h.caricaCartella(c.string()) == 2, "due file .hwdb letti");
            auto q = h.cerca("sensor:modalias:x:y");
            CHECK(q["ACCEL_MOUNT_MATRIX"] == "1, 0, 0; 0, 1, 0; 0, 0, 1", "vince il nome piu' avanti: %s", q["ACCEL_MOUNT_MATRIX"].c_str());
            CHECK(q["ACCEL_LOCATION"] == "base", "le proprieta' non ripetute restano");
            Hwdb vuota;
            CHECK(vuota.caricaCartella((t.radice / "non-esiste").string()) == 0, "cartella assente: 0 file");
        }
        const std::string modalias = "sensor:modalias:acpi:MXC6655:MXC6655::";
        auto prova = [&](const char* dmi, const Hwdb& h, int rotPannello, std::string* mont, std::string* totale) {
            FintoSys s;
            s.dmi(dmi);
            auto d = s.dispositivo(0, "pci0000:00/i2c-3/i2c-MXC6655:00", "i2c", "acpi:MXC6655:MXC6655:", "mxc4005");
            accel3(d, 0, 4096, 0, "0.0023");
            auto v = trovaSensori(s.radice, h, prop, nullptr);
            if (v.size() != 1) return false;
            std::string orig;
            *mont = v[0].montaggio.testo();
            *totale = matriceFinale(v[0], prop, rotPannello, &orig).testo();
            return true;
        };
        std::string m, t;
        // Hi10 Max V2: voce nostra (S3, 2026-12-07: chip allineato al pannello, identita'). Totale = C * M con pannello 0.
        CHECK(prova(kDmiMaxV2, hwdb, 0, &m, &t), "Hi10 Max V2: un sensore");
        CHECK(m == "1, 0, 0; 0, 1, 0; 0, 0, 1", "Hi10 Max V2 montaggio: %s", m.c_str());
        CHECK(t == "-1, 0, 0; 0, -1, 0; 0, 0, 1", "Hi10 Max V2 totale con pannello 0: %s", t.c_str());
        // Solo con la tabella di systemd si ha ancora la matrice vecchia (e il totale sbagliato osservato sul tablet).
        CHECK(prova(kDmiMaxV2, hwdbSystemd, 0, &m, &t), "Hi10 Max V2 con solo systemd");
        CHECK(m == "0, -1, 0; 1, 0, 0; 0, 0, 1" && t == "0, 1, 0; -1, 0, 0; 0, 0, 1", "solo systemd: %s -> %s", m.c_str(), t.c_str());
        // Hi10 Max con un'altra scheda, un'altra revisione o senza dati di scheda: invariato (voce di systemd).
        for (const char* dmi : {kDmiMaxAltraScheda, kDmiMaxSenzaScheda}) {
            CHECK(prova(dmi, hwdb, 0, &m, &t), "Hi10 Max non V2: un sensore");
            CHECK(m == "0, -1, 0; 1, 0, 0; 0, 0, 1", "Hi10 Max non V2 montaggio: %s", m.c_str());
            CHECK(t == "0, 1, 0; -1, 0, 0; 0, 0, 1", "Hi10 Max non V2 totale con pannello 0: %s", t.c_str());
        }
        // La chiave e lo schema della voce nostra, a mano.
        auto q = hwdb.cerca(modalias + kDmiMaxV2);
        CHECK(q["ACCEL_MOUNT_MATRIX"] == "1, 0, 0; 0, 1, 0; 0, 0, 1", "chiave V2 diretta: %s", q["ACCEL_MOUNT_MATRIX"].c_str());
        q = hwdb.cerca(modalias + kDmiMaxAltraScheda);
        CHECK(q["ACCEL_MOUNT_MATRIX"] == "0, -1, 0; 1, 0, 0; 0, 0, 1", "chiave altra scheda diretta: %s", q["ACCEL_MOUNT_MATRIX"].c_str());
        // Hi10 X1 (da217): invariato con i file in piu', anche con pannello 90 (totale diag(-1,-1,1)).
        {
            FintoSys s;
            s.dmi(kDmiChuwi);
            auto d = s.dispositivo(0, "pci0000:00/i2c-6/i2c-NSA2513:00", "i2c", "acpi:NSA2513:NSA2513:", "da217");
            accel3(d, 0, -4000, 0, "0.002395019");
            auto v = trovaSensori(s.radice, hwdb, prop, nullptr);
            std::string o;
            CHECK(v.size() == 1 && v[0].montaggio.testo() == "0, 1, 0; -1, 0, 0; 0, 0, 1", "Hi10 X1 montaggio invariato");
            CHECK(v.size() == 1 && matriceFinale(v[0], prop, 90, &o).testo() == "-1, 0, 0; 0, -1, 0; 0, 0, 1", "Hi10 X1 totale invariato con pannello 90");
        }
    }

    printf("\n%d controlli, %d errori\n", g_prove, g_errori);
    return g_errori ? 1 : 0;
}
