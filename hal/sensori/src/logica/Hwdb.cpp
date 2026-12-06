#include "Hwdb.h"

#include <fnmatch.h>

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <sstream>

namespace chuwi::sensori {

static std::string togliSpazi(const std::string& s) {
    size_t a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    size_t b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

bool Hwdb::caricaFile(const std::string& percorso) {
    std::ifstream f(percorso);
    if (!f) return false;
    std::stringstream ss;
    ss << f.rdbuf();
    caricaTesto(ss.str());
    return true;
}

int Hwdb::caricaCartella(const std::string& cartella) {
    std::vector<std::string> nomi;
    std::error_code ec;
    for (const auto& e : std::filesystem::directory_iterator(cartella, ec)) {
        std::string n = e.path().filename().string();
        if (n.size() > 5 && n.compare(n.size() - 5, 5, ".hwdb") == 0 && e.is_regular_file(ec)) nomi.push_back(n);
    }
    std::sort(nomi.begin(), nomi.end());
    int letti = 0;
    for (const auto& n : nomi) {
        if (caricaFile(cartella + "/" + n)) letti++;
    }
    return letti;
}

void Hwdb::caricaTesto(const std::string& testo) {
    std::istringstream in(testo);
    std::string riga;
    Record corrente;
    bool inProprieta = false;
    auto chiudi = [&]() {
        if (!corrente.schemi.empty()) mRecord.push_back(corrente);
        corrente = Record();
        inProprieta = false;
    };
    while (std::getline(in, riga)) {
        if (!riga.empty() && riga.back() == '\r') riga.pop_back();
        if (togliSpazi(riga).empty()) {  // riga vuota: fine del record
            chiudi();
            continue;
        }
        if (riga[0] == '#') continue;  // commento a se' (anche dentro un record)
        if (riga[0] == ' ' || riga[0] == '\t') {
            // proprieta' KEY=VALUE
            std::string r = togliSpazi(riga);
            if (r[0] == '#') continue;
            size_t eq = r.find('=');
            if (eq == std::string::npos || corrente.schemi.empty()) continue;
            corrente.proprieta.emplace_back(togliSpazi(r.substr(0, eq)), togliSpazi(r.substr(eq + 1)));
            inProprieta = true;
            continue;
        }
        // Riga di schema. Dopo le proprieta' uno schema nuovo apre un nuovo record. Gli schemi non
        // contengono spazi: spazi e testo dopo sono un commento (es. "...:*    # Spin 1").
        if (inProprieta) chiudi();
        size_t sp = riga.find_first_of(" \t");
        corrente.schemi.push_back(sp == std::string::npos ? riga : riga.substr(0, sp));
    }
    chiudi();
}

std::map<std::string, std::string> Hwdb::cerca(const std::string& chiave) const {
    std::map<std::string, std::string> r;
    for (const auto& rec : mRecord) {
        bool trovato = false;
        for (const auto& s : rec.schemi) {
            if (fnmatch(s.c_str(), chiave.c_str(), 0) == 0) {
                trovato = true;
                break;
            }
        }
        if (!trovato) continue;
        for (const auto& [k, v] : rec.proprieta) r[k] = v;
    }
    return r;
}

}  // namespace chuwi::sensori
