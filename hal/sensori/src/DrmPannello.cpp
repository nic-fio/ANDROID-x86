// "panel orientation" del connettore DRM interno: la stessa informazione che drm_hwcomposer passa a
// SurfaceFlinger come installOrientation (RIGHT_UP -> 90, LEFT_UP -> 270, BOTTOM_UP -> 180).
#include "DrmPannello.h"

#include <android-base/logging.h>
#include <fcntl.h>
#include <unistd.h>
#include <xf86drm.h>
#include <xf86drmMode.h>

#include <dirent.h>

#include <cstring>
#include <string>
#include <vector>

namespace chuwi::sensori {

namespace {

// Lo stesso elenco di drm_hwcomposer (e di chuwi-schermo-scelta): schermi interni.
bool interno(uint32_t tipo) {
    return tipo == DRM_MODE_CONNECTOR_LVDS || tipo == DRM_MODE_CONNECTOR_eDP || tipo == DRM_MODE_CONNECTOR_DSI ||
           tipo == DRM_MODE_CONNECTOR_DPI || tipo == DRM_MODE_CONNECTOR_VIRTUAL || tipo == DRM_MODE_CONNECTOR_SPI;
}

// -1 se il connettore non ha la proprieta'; altrimenti gradi 0/90/180/270.
int leggiOrientamento(int fd, uint32_t idConnettore) {
    drmModeObjectProperties* pr = drmModeObjectGetProperties(fd, idConnettore, DRM_MODE_OBJECT_CONNECTOR);
    if (!pr) return -1;
    int gradi = -1;
    for (uint32_t i = 0; i < pr->count_props && gradi < 0; i++) {
        drmModePropertyRes* p = drmModeGetProperty(fd, pr->props[i]);
        if (!p) continue;
        if (strcmp(p->name, "panel orientation") == 0) {
            gradi = 0;
            for (int e = 0; e < p->count_enums; e++) {
                if (p->enums[e].value != pr->prop_values[i]) continue;
                const std::string nome = p->enums[e].name;
                if (nome == "Upside Down") gradi = 180;
                else if (nome == "Left Side Up") gradi = 270;
                else if (nome == "Right Side Up") gradi = 90;
            }
        }
        drmModeFreeProperty(p);
    }
    drmModeFreeObjectProperties(pr);
    return gradi;
}

}  // namespace

int rotazioneDaDrm() {
    DIR* d = opendir("/dev/dri");
    if (!d) return 0;
    std::vector<std::string> schede;
    while (dirent* e = readdir(d))
        if (strncmp(e->d_name, "card", 4) == 0) schede.push_back(std::string("/dev/dri/") + e->d_name);
    closedir(d);

    int esterno = -1;  // orientamento del primo schermo collegato non interno (ripiego)
    for (const auto& s : schede) {
        int fd = open(s.c_str(), O_RDWR | O_CLOEXEC);
        if (fd < 0) continue;
        drmModeRes* r = drmModeGetResources(fd);
        int interno_trovato = -1;
        for (int i = 0; r && i < r->count_connectors && interno_trovato < 0; i++) {
            drmModeConnector* c = drmModeGetConnector(fd, r->connectors[i]);
            if (!c) continue;
            if (c->connection == DRM_MODE_CONNECTED) {
                int g = leggiOrientamento(fd, c->connector_id);
                if (g < 0) g = 0;
                if (interno(c->connector_type)) {
                    interno_trovato = g;
                    LOG(VERBOSE) << "pannello interno su " << s << ": orientamento " << g;
                } else if (esterno < 0) {
                    esterno = g;
                }
            }
            drmModeFreeConnector(c);
        }
        if (r) drmModeFreeResources(r);
        close(fd);
        if (interno_trovato >= 0) return interno_trovato;
    }
    return esterno < 0 ? 0 : esterno;
}

}  // namespace chuwi::sensori
