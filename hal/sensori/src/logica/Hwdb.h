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
    // Carica tutti i file `*.hwdb` della cartella in ordine di nome (come udev con hwdb.d: i file con
    // il nome piu' avanti vincono a parita' di proprieta'). Ritorna quanti file ha letto (0 se la
    // cartella manca o non ne ha).
    int caricaCartella(const std::string& cartella);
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
