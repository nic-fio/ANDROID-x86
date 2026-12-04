// Vettori e matrici 3x3 per orientare i sensori (vedi LEGGIMI.md, sezione "Riferimento degli assi").
#pragma once

#include <string>

namespace chuwi::sensori {

struct Vec3 {
    double x = 0, y = 0, z = 0;
};

// Matrice 3x3, righe come nel formato IIO / hwdb: "a, b, c; d, e, f; g, h, i".
// applica(v) = M * v (v colonna): x' = a*x + b*y + c*z, ecc.
struct Matrice {
    double m[3][3] = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}};

    static Matrice identita() { return Matrice(); }
    // Legge "a, b, c; d, e, f; g, h, i" (separatori di colonna: virgola o spazio). false se non sono
    // esattamente 9 numeri.
    static bool analizza(const std::string& testo, Matrice* fuori);
    // Rotazione attorno a z che porta un vettore dal riferimento del PANNELLO a quello NATURALE del
    // dispositivo, per un pannello installato ruotato di `gradi` (0, 90, 180, 270: stessi valori di
    // installOrientation / ro.surface_flinger.primary_display_orientation). Ragionamento nel LEGGIMI.
    static Matrice daPannelloANaturale(int gradi);
    // Conversione dalla convenzione degli assi di Linux (systemd / iio-sensor-proxy: "normale" = accel_y < 0,
    // "left-up" = accel_x > 0) a quella di Android (dritto = y = +g): rotazione di 180 gradi attorno a z,
    // diag(-1, -1, 1). Va applicata dopo la matrice di montaggio dei sensori IIO veri. Ragionamento nel LEGGIMI.
    static Matrice daLinuxAdAndroid();

    Vec3 applica(const Vec3& v) const;
    Matrice per(const Matrice& b) const;  // this * b: prima b, poi this
    bool operator==(const Matrice& b) const;
    std::string testo() const;  // "a, b, c; d, e, f; g, h, i" (interi senza decimali)
};

}  // namespace chuwi::sensori
