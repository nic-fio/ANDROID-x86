// chuwi_init_dev_config: riconoscimento dell'hardware all'avvio (binario init-dev-config). Vedi LEGGIMI.md.
//
// Lo lancia init in early-init con "exec_start init_dev_config" (system/core/rootdir/init.rc), PRIMA di
// apexd-bootstrap, nel dominio SELinux init_dev_config (utente system). In quel momento sono leggibili
// l'identita' della macchina (DMI, ID ACPI, PCI) ma non ancora i driver (IIO, ALSA, DRM). Pubblica
// proprieta' ro.vendor.chuwi.hw.* (elenco e significato nel LEGGIMI): la Diagnostica le legge, le regole
// rc e gli overlay le usano. La SKU passa da un ponte in vendor_init (SEL-36: init_dev_config non puo'
// scrivere ro.boot.product.vendor.sku).
//
// Init non ha timeout per exec_start: il binario si protegge da solo. Nessuna attesa, nessun ciclo
// senza fine; un timer (ITIMER_REAL, kTempoMassimoMs) termina il processo se qualcosa si blocca, e
// il controllo del tempo tra un passo e l'altro lascia il rapporto "parziale". Esce sempre con 0.
//
// Rotazione automatica (R-D3): ro.vendor.chuwi.hw.rotazione.auto=1 solo se un dispositivo ACPI ha una
// matrice di montaggio dichiarata in una voce hwdb (le stesse tabelle e lo stesso confronto dell'HAL sensori:
// libchuwisensorilogica). La matrice del firmware (ROTM) si vede solo a driver caricato: non e' una fonte
// decidibile qui.
//
// Solo nelle build di sviluppo (CHUWI_SVILUPPO): scenari di prova da riga di comando del kernel,
// androidboot.chuwi.initdev=fallisci|crash|lento|blocca (ro.boot.chuwi.initdev) e un ID ACPI finto,
// androidboot.chuwi.initdev.acpi=<ID> (aggiunto all'elenco dei dispositivi ACPI).
#include <android-base/properties.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#include <string>
#include <vector>

#include "Hwdb.h"
#include "Matrice.h"

namespace {

constexpr long kTempoMassimoMs = 500;       // oltre, il rapporto e' "parziale" (nessun altro passo)
constexpr long kTimerMs = 700;              // ultima difesa: il processo viene terminato
constexpr size_t kMaxRo = 91;               // lunghezza massima del valore di una proprieta' ro.
const char* kCartellaHwdb = "/vendor/etc/chuwi-sensori";

int kmsg_fd = -1;

long ms_monotonico() {
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

// Riga in kmsg: solo build di sviluppo (/dev/kmsg_debug). In produzione: registro di init e proprieta'.
void log_kmsg(const char* fmt, ...) {
    if (kmsg_fd < 0) return;
    char buf[512];
    int n = snprintf(buf, sizeof(buf), "chuwi_init_dev_config: ");
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf + n, sizeof(buf) - n, fmt, ap);
    va_end(ap);
    dprintf(kmsg_fd, "%s\n", buf);
}

std::string leggi_file(const std::string& percorso, const char* se_manca = "n/d") {
    int fd = open(percorso.c_str(), O_RDONLY | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return se_manca;
    char buf[512];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n < 0) return se_manca;
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == ' ')) n--;
    if (n == 0) return se_manca;
    return std::string(buf, n);
}

void imposta(const std::string& nome, std::string valore) {
    if (valore.size() > kMaxRo) valore.resize(kMaxRo);
    bool ok = android::base::SetProperty(nome, valore);
    log_kmsg("setprop %s=%s -> %s", nome.c_str(), valore.c_str(), ok ? "OK" : "RIFIUTATA");
}

std::vector<std::string> elenco(const std::string& cartella) {
    std::vector<std::string> r;
    if (DIR* d = opendir(cartella.c_str())) {
        while (dirent* e = readdir(d)) {
            if (e->d_name[0] != '.') r.push_back(e->d_name);
        }
        closedir(d);
    }
    return r;
}

void arma_timer() {
    signal(SIGALRM, SIG_DFL);  // azione predefinita: termina il processo
    itimerval t = {};
    t.it_value.tv_usec = (kTimerMs % 1000) * 1000;
    t.it_value.tv_sec = kTimerMs / 1000;
    setitimer(ITIMER_REAL, &t, nullptr);
}

}  // namespace

int main() {
    const long t0 = ms_monotonico();
    arma_timer();
#ifdef CHUWI_SVILUPPO
    kmsg_fd = open("/dev/kmsg_debug", O_WRONLY | O_CLOEXEC | O_NONBLOCK);
    const std::string scenario = android::base::GetProperty("ro.boot.chuwi.initdev", "");
    const std::string acpi_finto = android::base::GetProperty("ro.boot.chuwi.initdev.acpi", "");
    log_kmsg("avvio (sviluppo, t=%ld ms, scenario='%s', acpi finto='%s')", t0, scenario.c_str(), acpi_finto.c_str());
    if (scenario == "fallisci") return 1;
    if (scenario == "crash") abort();
    if (scenario == "lento") sleep(3);
    if (scenario == "blocca") for (;;) {}
#else
    const std::string acpi_finto;
#endif
    auto scaduto = [&] { return ms_monotonico() - t0 > kTempoMassimoMs; };
    bool parziale = false;

    // --- Identita': DMI (valori e modalias che l'hwdb usa per le chiavi "dmi:...") ---
    const std::string dmi = "/sys/class/dmi/id/";
    const std::string sys_vendor = leggi_file(dmi + "sys_vendor");
    const std::string product = leggi_file(dmi + "product_name");
    const std::string board = leggi_file(dmi + "board_name");
    const std::string board_version = leggi_file(dmi + "board_version");
    const std::string dmi_modalias = leggi_file(dmi + "modalias", "");

    // SKU di prova derivata dal DMI (la logica vera delle SKU e' un lavoro a parte).
    const bool hi10max = sys_vendor.find("CHUWI") != std::string::npos && product == "Hi10 Max" &&
                         board == "CW132M" && board_version == "V2";
    const std::string sku = hi10max ? "hi10max-v2" : "generico";

    // --- ACPI e PCI: conteggi; ACPI anche per cercare una matrice dichiarata ---
    std::vector<std::string> acpi = elenco("/sys/bus/acpi/devices");
    const std::vector<std::string> pci = elenco("/sys/bus/pci/devices");

    std::string fonte = "nessuna", fonte_id;
    if (!dmi_modalias.empty()) {
        chuwi::sensori::Hwdb hwdb;
        const int file = hwdb.caricaCartella(kCartellaHwdb);
        log_kmsg("hwdb: %d file, %zu record (%ld ms)", file, hwdb.record(), ms_monotonico() - t0);
        std::vector<std::string> modalias;
        for (const auto& d : acpi) modalias.push_back(leggi_file("/sys/bus/acpi/devices/" + d + "/modalias", ""));
        if (!acpi_finto.empty()) modalias.push_back("acpi:" + acpi_finto + ":");
        for (const auto& m : modalias) {
            if (scaduto()) { parziale = true; break; }
            if (m.rfind("acpi:", 0) != 0) continue;
            const auto p = hwdb.cerca("sensor:modalias:" + m + ":" + dmi_modalias);
            const auto mm = p.find("ACCEL_MOUNT_MATRIX");
            chuwi::sensori::Matrice matrice;
            if (mm != p.end() && chuwi::sensori::Matrice::analizza(mm->second, &matrice)) {
                fonte = "hwdb";
                fonte_id = m;
                break;
            }
        }
    }
    if (scaduto()) parziale = true;

    log_kmsg("DMI sys_vendor='%s' product='%s' board='%s' board_version='%s'", sys_vendor.c_str(), product.c_str(),
             board.c_str(), board_version.c_str());
    log_kmsg("ACPI %zu, PCI %zu, SKU %s, rotazione fonte=%s %s", acpi.size(), pci.size(), sku.c_str(), fonte.c_str(),
             fonte_id.c_str());

    // --- Pubblicazione (nomi e significato: LEGGIMI.md; la Diagnostica li legge) ---
    const std::string p = "ro.vendor.chuwi.hw.";
    imposta(p + "dmi.sys_vendor", sys_vendor);
    imposta(p + "dmi.product", product);
    imposta(p + "dmi.board", board);
    imposta(p + "dmi.board_version", board_version);
    imposta(p + "acpi.count", std::to_string(acpi.size()));
    imposta(p + "pci.count", std::to_string(pci.size()));
    imposta(p + "sku", sku);  // il ponte vendor_init la copia in ro.boot.product.vendor.sku
    imposta(p + "rotazione.fonte", fonte);
    imposta(p + "rotazione.id", fonte_id.empty() ? "n/d" : fonte_id);
    imposta(p + "rotazione.auto", fonte == "hwdb" ? "1" : "0");  // condizione dell'overlay SettingsProvider
    imposta(p + "ms", std::to_string(ms_monotonico() - t0));
    imposta(p + "stato", parziale ? "parziale" : "ok");  // ultima: indica che la pubblicazione e' finita
    log_kmsg("fine, %ld ms, stato %s", ms_monotonico() - t0, parziale ? "parziale" : "ok");
    return 0;
}
