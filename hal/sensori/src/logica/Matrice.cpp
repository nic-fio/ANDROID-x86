#include "Matrice.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>

namespace chuwi::sensori {

bool Matrice::analizza(const std::string& testo, Matrice* fuori) {
    Matrice r;
    int n = 0;
    const char* p = testo.c_str();
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == ',' || *p == ';' || *p == '\n' || *p == '\r') p++;
        if (!*p) break;
        char* fine = nullptr;
        double v = strtod(p, &fine);
        if (fine == p) return false;  // non e' un numero
        if (n >= 9) return false;     // troppi numeri
        r.m[n / 3][n % 3] = v;
        n++;
        p = fine;
    }
    if (n != 9) return false;
    *fuori = r;
    return true;
}

Matrice Matrice::daLinuxAdAndroid() {
    // Linux (Windows-like): tablet dritto -> y = -g, ruotato in senso orario -> x = +g.
    // Android: dritto -> y = +g, ruotato in senso orario -> x = -g. z (fuori dallo schermo) uguale.
    Matrice c;
    c.m[0][0] = -1;
    c.m[1][1] = -1;
    return c;
}

Matrice Matrice::daPannelloANaturale(int gradi) {
    // DRM "panel orientation": RIGHT_UP = "il lato destro del pannello coincide col lato alto della
    // scocca" (drm_connector.h); drm_hwcomposer lo traduce in ROT_90 = installOrientation 90. Dunque
    // x_pannello = +y_naturale e y_pannello = -x_naturale, cioe' x_nat = -y_pan, y_nat = +x_pan.
    // 270 (LEFT_UP) e' l'inversa, 180 (BOTTOM_UP) il ribaltamento di x e y.
    Matrice r;
    switch (((gradi % 360) + 360) % 360) {
        case 90:
            r.m[0][0] = 0; r.m[0][1] = -1;
            r.m[1][0] = 1; r.m[1][1] = 0;
            break;
        case 180:
            r.m[0][0] = -1; r.m[1][1] = -1;
            break;
        case 270:
            r.m[0][0] = 0; r.m[0][1] = 1;
            r.m[1][0] = -1; r.m[1][1] = 0;
            break;
        default:
            break;
    }
    return r;
}

Vec3 Matrice::applica(const Vec3& v) const {
    return {m[0][0] * v.x + m[0][1] * v.y + m[0][2] * v.z,
            m[1][0] * v.x + m[1][1] * v.y + m[1][2] * v.z,
            m[2][0] * v.x + m[2][1] * v.y + m[2][2] * v.z};
}

Matrice Matrice::per(const Matrice& b) const {
    Matrice r;
    for (int i = 0; i < 3; i++)
        for (int j = 0; j < 3; j++) {
            r.m[i][j] = 0;
            for (int k = 0; k < 3; k++) r.m[i][j] += m[i][k] * b.m[k][j];
        }
    return r;
}

bool Matrice::operator==(const Matrice& b) const {
    for (int i = 0; i < 3; i++)
        for (int j = 0; j < 3; j++)
            if (std::fabs(m[i][j] - b.m[i][j]) > 1e-9) return false;
    return true;
}

std::string Matrice::testo() const {
    std::string s;
    for (int i = 0; i < 3; i++) {
        for (int j = 0; j < 3; j++) {
            char buf[32];
            double v = m[i][j];
            if (v == std::floor(v)) snprintf(buf, sizeof buf, "%d", static_cast<int>(v));
            else snprintf(buf, sizeof buf, "%g", v);
            s += buf;
            if (j < 2) s += ", ";
        }
        if (i < 2) s += "; ";
    }
    return s;
}

}  // namespace chuwi::sensori
