// Stampa le proprieta' hwdb trovate dal nostro lettore per ogni chiave letta da stdin (una per riga),
// nello stesso formato di `systemd-hwdb query` (KEY=VALUE, poi riga vuota). Serve a confronta-hwdb.sh.
#include <iostream>

#include "../src/logica/Hwdb.h"

int main(int argc, char** argv) {
    chuwi::sensori::Hwdb h;
    if (argc < 2 || !h.caricaFile(argv[1])) return 2;
    std::string chiave;
    while (std::getline(std::cin, chiave)) {
        for (auto& [k, v] : h.cerca(chiave)) std::cout << k << "=" << v << "\n";
        std::cout << "\n";
    }
    return 0;
}
