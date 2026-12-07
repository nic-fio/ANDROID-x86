// Stampa le proprieta' hwdb trovate dal nostro lettore per ogni chiave letta da stdin (una per riga; argomento: file o cartella di file hwdb),
// nello stesso formato di `systemd-hwdb query` (KEY=VALUE, poi riga vuota). Serve a confronta-hwdb.sh.
#include <filesystem>
#include <iostream>

#include "../src/logica/Hwdb.h"

int main(int argc, char** argv) {
    chuwi::sensori::Hwdb h;
    if (argc < 2) return 2;
    // Un file, oppure una cartella (tutti i *.hwdb in ordine di nome, come l'HAL).
    if (std::filesystem::is_directory(argv[1]) ? h.caricaCartella(argv[1]) == 0 : !h.caricaFile(argv[1])) return 2;
    std::string chiave;
    while (std::getline(std::cin, chiave)) {
        for (auto& [k, v] : h.cerca(chiave)) std::cout << k << "=" << v << "\n";
        std::cout << "\n";
    }
    return 0;
}
