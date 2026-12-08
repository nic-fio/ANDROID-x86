// Prova sull'host di chuwi/verso_usb.h: stampa il verso di ogni nodo video e l'elenco delle camere USB di un albero sysfs
// (vero o finto). Uso: verso-usb-cli [RADICE_SYSFS]. Vedi script/prove/prova-verso-usb.sh.
#include <chuwi/verso_usb.h>

#include <cstdio>
#include <filesystem>
#include <set>
#include <string>

int main(int argc, char** argv) {
    const std::string radice = argc > 1 ? argv[1] : "";
    namespace fs = std::filesystem;
    const fs::path base = radice.empty() ? fs::path("/sys") : fs::path(radice);
    std::set<std::string> nodi;
    std::error_code ec;
    for (fs::directory_iterator it(base / "class" / "video4linux", ec), fine; !ec && it != fine; it.increment(ec))
        nodi.insert(it->path().filename().string());
    for (const auto& n : nodi) {
        const auto c = chuwi::versousb::versoDelNodo(n, radice);
        std::printf("nodo %s: %s [%s]\n", n.c_str(), chuwi::versousb::nomeVerso(c.verso), c.motivo.c_str());
    }
    return 0;
}
