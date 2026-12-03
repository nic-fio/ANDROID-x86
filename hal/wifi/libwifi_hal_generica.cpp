// Libreria "del fornitore" minima e GENERICA per l'HAL Wi-Fi legacy di AOSP (binario 3-A).
//
// L'HAL Wi-Fi di AOSP (android.hardware.wifi-service) non parte senza una libreria che dia le funzioni
// di base (inizializza, elenca le interfacce, ciclo degli eventi, chiudi): la libreria di ripiego di AOSP
// (libwifi-hal-fallback) risponde "non supportato" a tutto e l'HAL rifiuta di avviarsi. I fornitori di
// chip ne portano una a testa (Qualcomm, Broadcom, ...); qui ce n'e' una sola, valida per qualunque
// driver nl80211 (cfg80211), perche' non parla con il chip: l'accensione, la scansione, il
// collegamento e i dati passano tutti da wpa_supplicant e wificond su nl80211, non dall'HAL.
//
// Che cosa fa:
//   - wifi_wait_for_driver_ready: aspetta (al piu' kAttesaDriverSecondi) che esista un'interfaccia
//     senza fili; il modulo del driver lo carica il caricamento moduli per modalias, e le schede
//     (firmware compreso) possono metterci qualche secondo a comparire;
//   - wifi_get_ifaces / wifi_get_iface_name: le interfacce senza fili sono quelle di /sys/class/net
//     che hanno phy80211, qualunque sia il nome (wlan0, wlan1, ...);
//   - wifi_initialize / wifi_event_loop / wifi_cleanup: ciclo degli eventi che non fa nulla ma si
//     ferma quando l'HAL lo chiede;
//   - tutto il resto resta com'e' lo lascia l'HAL (funzioni di chip "non supportate"): niente scansione
//     di fornitore (gscan), statistiche di collegamento, RTT, NAN, ... Le funzioni che servono alla
//     vita di tutti i giorni (STA, AP, P2P) non le richiede.
// Non c'e' nessun valore legato a un modello di macchina.

#include <android/log.h>
#include <dirent.h>
#include <errno.h>
#include <poll.h>
#include <string.h>
#include <sys/eventfd.h>
#include <unistd.h>

#include <atomic>
#include <map>
#include <mutex>
#include <string>
#include <vector>

#include "hardware_legacy/wifi_hal.h"

#define LOG_TAG "wifi-hal-generica"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

namespace {

constexpr int kAttesaDriverSecondi = 10;

// Una interfaccia: nome e basta. Gli oggetti non vengono mai liberati (sono pochi e l'HAL tiene i
// puntatori finche' non richiede l'elenco di nuovo), cosi' un puntatore dato una volta resta valido.
std::mutex g_mutex_ifaces;
std::map<std::string, wifi_interface_info*> g_ifaces;  // nome -> handle
std::vector<wifi_interface_handle> g_handles;          // ultimo elenco restituito

}  // namespace

struct wifi_interface_info {
    char name[IFNAMSIZ];
};

// Stato globale di una sessione dell'HAL. Due riferimenti: il ciclo degli eventi e wifi_cleanup; chi
// finisce per ultimo libera.
struct wifi_info {
    int stop_fd;  // eventfd: scrivere vi sveglia il ciclo degli eventi
    std::atomic<int> refs;
};

namespace {

void rilascia(wifi_info* h) {
    if (h->refs.fetch_sub(1) == 1) {
        close(h->stop_fd);
        delete h;
    }
}

// Nomi delle interfacce senza fili presenti ora (netdev di cfg80211: hanno /sys/class/net/<n>/phy80211).
std::vector<std::string> elencaInterfacce() {
    std::vector<std::string> nomi;
    DIR* d = opendir("/sys/class/net");
    if (!d) return nomi;
    while (dirent* e = readdir(d)) {
        if (e->d_name[0] == '.') continue;
        std::string percorso = std::string("/sys/class/net/") + e->d_name + "/phy80211";
        if (access(percorso.c_str(), F_OK) == 0 && strlen(e->d_name) < IFNAMSIZ) {
            nomi.push_back(e->d_name);
        }
    }
    closedir(d);
    return nomi;
}

wifi_error aspettaDriver() {
    for (int s = 0; s < kAttesaDriverSecondi * 4; ++s) {
        if (!elencaInterfacce().empty()) return WIFI_SUCCESS;
        usleep(250 * 1000);
    }
    LOGE("nessuna interfaccia senza fili comparsa in %d s: manca il driver o il firmware", kAttesaDriverSecondi);
    return WIFI_ERROR_TIMED_OUT;
}

wifi_error inizializza(wifi_handle* handle) {
    int fd = eventfd(0, EFD_CLOEXEC);
    if (fd < 0) {
        LOGE("eventfd fallito");
        return WIFI_ERROR_UNKNOWN;
    }
    wifi_info* h = new wifi_info;
    h->stop_fd = fd;
    h->refs = 2;  // ciclo degli eventi + wifi_cleanup
    *handle = h;
    return WIFI_SUCCESS;
}

void cicloEventi(wifi_handle handle) {
    if (!handle) return;
    pollfd p = {handle->stop_fd, POLLIN, 0};
    while (true) {
        int r = poll(&p, 1, -1);
        if (r > 0) break;
        if (r < 0 && errno != EINTR) break;
    }
    rilascia(handle);
}

void pulisci(wifi_handle handle, wifi_cleaned_up_handler handler) {
    if (!handle) return;
    uint64_t uno = 1;
    if (write(handle->stop_fd, &uno, sizeof(uno)) != sizeof(uno)) {
        LOGE("scrittura sull'eventfd fallita");
    }
    // L'HAL vuole la richiamata nello stesso thread di wifi_cleanup (prende un mutex ricorsivo).
    if (handler) handler(handle);
    rilascia(handle);
}

wifi_error elencaInterfacceHal(wifi_handle handle, int* num, wifi_interface_handle** interfacce) {
    if (!handle || !num || !interfacce) return WIFI_ERROR_INVALID_ARGS;
    std::lock_guard<std::mutex> lock(g_mutex_ifaces);
    g_handles.clear();
    for (const std::string& nome : elencaInterfacce()) {
        auto it = g_ifaces.find(nome);
        if (it == g_ifaces.end()) {
            auto* i = new wifi_interface_info;
            memset(i, 0, sizeof(*i));
            strncpy(i->name, nome.c_str(), IFNAMSIZ - 1);
            it = g_ifaces.emplace(nome, i).first;
        }
        g_handles.push_back(it->second);
    }
    *num = static_cast<int>(g_handles.size());
    *interfacce = g_handles.data();
    return WIFI_SUCCESS;
}

wifi_error nomeInterfaccia(wifi_interface_handle handle, char* name, size_t size) {
    if (!handle || (!name && size > 0)) return WIFI_ERROR_INVALID_ARGS;
    if (size < strlen(handle->name) + 1) return WIFI_ERROR_OUT_OF_MEMORY;
    strncpy(name, handle->name, size);
    return WIFI_SUCCESS;
}

}  // namespace

// L'HAL di AOSP prepara la tabella con le funzioni "non supportate" e poi chiama questa funzione
// (wifi_legacy_hal_factory.cpp, initLinkedHalFunctionTable): qui si sostituiscono solo quelle di base.
wifi_error init_wifi_vendor_hal_func_table(wifi_hal_fn* fn) {
    if (!fn) return WIFI_ERROR_UNKNOWN;
    fn->wifi_initialize = inizializza;
    fn->wifi_wait_for_driver_ready = aspettaDriver;
    fn->wifi_cleanup = pulisci;
    fn->wifi_event_loop = cicloEventi;
    fn->wifi_get_ifaces = elencaInterfacceHal;
    fn->wifi_get_iface_name = nomeInterfaccia;
    LOGI("HAL Wi-Fi generica: funzioni di base registrate");
    return WIFI_SUCCESS;
}
