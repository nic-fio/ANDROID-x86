// chuwi_init_dev_config: PROTOTIPO di prova (binario init-dev-config). Vedi LEGGIMI.md.
//
// Lo lancia init in early-init con "exec_start init_dev_config" (system/core/rootdir/init.rc), PRIMA di
// apexd-bootstrap, nel dominio SELinux init_dev_config. Qui legge l'identita' della macchina (DMI, ID
// ACPI, PCI), la scrive in kmsg, imposta una SKU di prova e una proprieta' vendor di prova e prova a
// scegliere un APEX con ro.boot.vendor.apex.<nome>. Niente logica di prodotto.
// Deve finire sempre con codice 0 e in fretta: init aspetta la fine di exec_start.
//
// Modo di prova (solo per misurare che cosa succede se il binario va male), da riga di comando del
// kernel androidboot.chuwi.initdev=<modo> (diventa ro.boot.chuwi.initdev): "fallisci" (esce con 1),
// "crash" (abort), "lento" (dorme 3 s). Assente = comportamento normale.
#include <android-base/properties.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <string>

static int kmsg_fd = -1;

static long ms_monotonico() {
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

// Una riga in kmsg (logd non c'e' ancora in early-init).
static void log_kmsg(const char* fmt, ...) {
    char buf[512];
    int n = snprintf(buf, sizeof(buf), "chuwi_init_dev_config: ");
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf + n, sizeof(buf) - n, fmt, ap);
    va_end(ap);
    if (kmsg_fd >= 0) {
        dprintf(kmsg_fd, "%s\n", buf);
    }
}

static std::string leggi_file(const std::string& percorso) {
    std::string r;
    int fd = open(percorso.c_str(), O_RDONLY | O_CLOEXEC);
    if (fd < 0) return "(errno " + std::to_string(errno) + ")";
    char buf[256];
    ssize_t n = read(fd, buf, sizeof(buf) - 1);
    close(fd);
    if (n < 0) return "(errno " + std::to_string(errno) + ")";
    buf[n] = 0;
    while (n > 0 && (buf[n - 1] == '\n' || buf[n - 1] == ' ')) buf[--n] = 0;
    return buf;
}

static void imposta(const char* nome, const std::string& valore) {
    bool ok = android::base::SetProperty(nome, valore);
    log_kmsg("setprop %s=%s -> %s", nome, valore.c_str(), ok ? "OK" : "RIFIUTATA");
}

int main() {
    const long t0 = ms_monotonico();
    // /dev/kmsg e' 0600 root: init_dev_config gira come utente system, quindi solo /dev/kmsg_debug
    // (0622, esiste nelle build debuggable). Senza, niente kmsg: restano le proprieta' e il registro di init.
    kmsg_fd = open("/dev/kmsg_debug", O_WRONLY | O_CLOEXEC);
    const int kmsg_errno = kmsg_fd < 0 ? errno : 0;
    log_kmsg("avvio (uid=%d, t=%ld ms, kmsg_errno=%d)", getuid(), t0, kmsg_errno);

    const std::string modo = android::base::GetProperty("ro.boot.chuwi.initdev", "");
    log_kmsg("modo di prova: '%s'", modo.c_str());
    if (modo == "fallisci") return 1;
    if (modo == "crash") abort();
    if (modo == "lento") sleep(3);

    // Identita' della macchina: DMI.
    const std::string dmi = "/sys/class/dmi/id/";
    const std::string sys_vendor = leggi_file(dmi + "sys_vendor");
    const std::string product_name = leggi_file(dmi + "product_name");
    const std::string board_name = leggi_file(dmi + "board_name");
    const std::string board_version = leggi_file(dmi + "board_version");
    log_kmsg("DMI sys_vendor='%s' product_name='%s' board_name='%s' board_version='%s'",
             sys_vendor.c_str(), product_name.c_str(), board_name.c_str(), board_version.c_str());

    // ID ACPI (nomi in /sys/bus/acpi/devices): totale e primi.
    int acpi_tot = 0;
    std::string acpi_primi;
    if (DIR* d = opendir("/sys/bus/acpi/devices")) {
        while (dirent* e = readdir(d)) {
            if (e->d_name[0] == '.') continue;
            if (acpi_tot++ < 6) acpi_primi += std::string(" ") + e->d_name;
        }
        closedir(d);
    } else {
        log_kmsg("ACPI: opendir errno %d", errno);
    }
    log_kmsg("ACPI: %d dispositivi, primi:%s", acpi_tot, acpi_primi.c_str());

    // PCI: totale e primi (BDF vendor:device).
    int pci_tot = 0;
    std::string pci_primi;
    if (DIR* d = opendir("/sys/bus/pci/devices")) {
        while (dirent* e = readdir(d)) {
            if (e->d_name[0] == '.') continue;
            if (pci_tot++ < 4) {
                const std::string base = std::string("/sys/bus/pci/devices/") + e->d_name + "/";
                pci_primi += std::string(" ") + e->d_name + "=" + leggi_file(base + "vendor") + ":" +
                             leggi_file(base + "device");
            }
        }
        closedir(d);
    } else {
        log_kmsg("PCI: opendir errno %d", errno);
    }
    log_kmsg("PCI: %d dispositivi, primi:%s", pci_tot, pci_primi.c_str());

    // SKU di prova derivata dal DMI.
    const bool hi10max = sys_vendor.find("CHUWI") != std::string::npos && product_name == "Hi10 Max" &&
                         board_name == "CW132M" && board_version == "V2";
    const std::string sku = hi10max ? "hi10max-v2" : "generico";
    log_kmsg("SKU scelta: %s", sku.c_str());

    imposta("ro.boot.product.vendor.sku", sku);          // prova diretta: attesa RIFIUTATA (neverallow di AOSP)
    imposta("ro.vendor.chuwi.initdev.sku", sku);         // proprieta' vendor nostra di prova
    imposta("ro.boot.vendor.apex.com.chuwi.prova", "none");  // scelta di APEX (nome inesistente)

    // Le stesse informazioni anche in proprieta' (ogni valore ro. al massimo 91 caratteri): leggibili con getprop.
    imposta("ro.vendor.chuwi.initdev.dmi", sys_vendor.substr(0, 30) + "|" + product_name + "|" + board_name + "|" + board_version);
    imposta("ro.vendor.chuwi.initdev.acpi", std::to_string(acpi_tot) + acpi_primi);
    imposta("ro.vendor.chuwi.initdev.pci", std::to_string(pci_tot) + pci_primi);
    imposta("ro.vendor.chuwi.initdev.t", std::to_string(t0) + "+" + std::to_string(ms_monotonico() - t0) + "ms kmsg_errno=" + std::to_string(kmsg_errno));
    log_kmsg("fine, durata %ld ms", ms_monotonico() - t0);
    if (kmsg_fd >= 0) close(kmsg_fd);
    return 0;
}
