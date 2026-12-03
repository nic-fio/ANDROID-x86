#include "Lettore.h"

#include <fcntl.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>

namespace chuwi::sensori {

void Attributo::chiudi() {
    if (mFd >= 0) close(mFd);
    mFd = -1;
}

bool Attributo::leggi(double* fuori) {
    for (int tentativo = 0; tentativo < 2; tentativo++) {
        if (mFd < 0) {
            mFd = open(mPercorso.c_str(), O_RDONLY | O_CLOEXEC);
            if (mFd < 0) return false;
        }
        char buf[64];
        ssize_t n = pread(mFd, buf, sizeof(buf) - 1, 0);
        if (n > 0) {
            buf[n] = 0;
            char* fine = nullptr;
            double v = strtod(buf, &fine);
            if (fine == buf) return false;
            *fuori = v;
            return true;
        }
        // lettura fallita (il dispositivo e' stato riavviato dal kernel?): riapre una volta
        close(mFd);
        mFd = -1;
    }
    return false;
}

Lettore::Lettore(const SensoreDescr& d, const Proprieta& prop) : mDescr(d), mProp(prop) {
    if (d.simulato) return;
    if (d.tipo == Tipo::Luce) {
        mLuce = Attributo(d.fileLuce);
    } else {
        for (int i = 0; i < 3; i++) mAssi[i] = Attributo(d.raw[i]);
    }
}

bool Lettore::leggiVettore(Vec3* fuori) {
    if (mDescr.simulato) {
        // "x,y,z" in m/s^2, nel riferimento del pannello (prima della rotazione di installazione).
        std::string t = mProp.leggi(kPropProva, "0,0,9.81");
        double v[3];
        if (sscanf(t.c_str(), " %lf , %lf , %lf", &v[0], &v[1], &v[2]) != 3) return false;
        *fuori = {v[0], v[1], v[2]};
        return true;
    }
    double raw[3];
    for (int i = 0; i < 3; i++)
        if (!mAssi[i].leggi(&raw[i])) return false;
    fuori->x = (raw[0] + mDescr.offset[0]) * mDescr.scala[0];
    fuori->y = (raw[1] + mDescr.offset[1]) * mDescr.scala[1];
    fuori->z = (raw[2] + mDescr.offset[2]) * mDescr.scala[2];
    return true;
}

bool Lettore::leggiLuce(float* fuori) {
    double v;
    if (!mLuce.leggi(&v)) return false;
    if (!mDescr.luceInLux) v = (v + mDescr.offsetLuce) * mDescr.scalaLuce;
    *fuori = static_cast<float>(v < 0 ? 0 : v);
    return true;
}

}  // namespace chuwi::sensori
