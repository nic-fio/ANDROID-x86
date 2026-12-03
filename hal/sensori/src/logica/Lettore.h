// Lettura dei valori di un sensore trovato da trovaSensori: file sysfs tenuti aperti e riletti
// con pread (sysfs lo permette), oppure, per il sensore simulato, la proprieta' kPropProva.
#pragma once

#include <string>
#include <utility>

#include "Sensori.h"

namespace chuwi::sensori {

// Un attributo sysfs numerico.
class Attributo {
  public:
    explicit Attributo(std::string percorso = "") : mPercorso(std::move(percorso)) {}
    Attributo(const Attributo&) = delete;
    Attributo& operator=(const Attributo&) = delete;
    Attributo(Attributo&& a) noexcept : mPercorso(std::move(a.mPercorso)), mFd(a.mFd) { a.mFd = -1; }
    Attributo& operator=(Attributo&& a) noexcept {
        if (this != &a) {
            chiudi();
            mPercorso = std::move(a.mPercorso);
            mFd = a.mFd;
            a.mFd = -1;
        }
        return *this;
    }
    ~Attributo() { chiudi(); }
    bool leggi(double* fuori);

  private:
    void chiudi();
    std::string mPercorso;
    int mFd = -1;
};

class Lettore {
  public:
    Lettore(const SensoreDescr& d, const Proprieta& prop);
    // Vettore nel riferimento del SENSORE (m/s^2 o rad/s), prima della matrice. false se la lettura fallisce.
    bool leggiVettore(Vec3* fuori);
    // Luce in lux.
    bool leggiLuce(float* fuori);

  private:
    const SensoreDescr mDescr;
    const Proprieta& mProp;
    Attributo mAssi[3];
    Attributo mLuce;
};

}  // namespace chuwi::sensori
