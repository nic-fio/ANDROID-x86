// Lettore della tabella hwdb di systemd (60-sensor.hwdb): coppie "schema di corrispondenza" ->
// proprieta'. Solo il formato testuale dei file .hwdb, senza la versione compilata (hwdb.bin).
#pragma once

#include <map>
#include <string>
#include <utility>
#include <vector>

namespace chuwi::sensori {

class Hwdb {
  public:
    // false se il file non si apre. Si possono caricare piu' file: i successivi vincono.
    bool caricaFile(const std::string& percorso);
    void caricaTesto(const std::string& testo);
    // Proprieta' di tutti i record il cui schema (glob stile fnmatch: * ? [..]) corrisponde alla
    // chiave. A parita' di proprieta' vince il record piu' tardi nel file (documentato nel LEGGIMI).
    std::map<std::string, std::string> cerca(const std::string& chiave) const;
    size_t record() const { return mRecord.size(); }

  private:
    struct Record {
        std::vector<std::string> schemi;
        std::vector<std::pair<std::string, std::string>> proprieta;
    };
    std::vector<Record> mRecord;
};

}  // namespace chuwi::sensori
