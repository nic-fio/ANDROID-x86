// chuwi-webcam-prova: client camera2 (NDK) per provare le webcam attraverso il servizio fotocamera di
// Android (cameraserver), non da V4L2 (binario 5-D). SOLO per le build di sviluppo.
//
// Uso:
//   chuwi-webcam-prova --elenco
//        stampa "PROVA: ELENCO n id..." (le fotocamere che Android dichiara) ed esce (0 anche se n = 0)
//   chuwi-webcam-prova [--id ID] [--dimensione LxA] [--salta N] [--attesa S] [--resta S] --uscita file.ppm
//        apre la fotocamera (la prima se manca --id), avvia un'anteprima YUV_420_888 in un AImageReader,
//        salta N fotogrammi (predefinito 8), salva il successivo come PPM (RGB) e stampa
//        "PROVA: FOTOGRAMMA larghezza altezza media=<luma> dev=<deviazione> byte=<n>";
//        con --resta continua a ricevere per S secondi e stampa "PROVA: RICEVUTI n in t s" e, se la
//        fotocamera viene staccata nel frattempo, "PROVA: DISCONNESSA".
// Codici d'uscita: 0 ok, 2 uso errato, 3 nessuna fotocamera / id non trovato, 4 apertura o sessione fallita,
// 5 nessun fotogramma entro --attesa (predefinito 20 s).

#include <android/binder_process.h>
#include <camera/NdkCameraCaptureSession.h>
#include <camera/NdkCameraDevice.h>
#include <camera/NdkCameraManager.h>
#include <camera/NdkCameraMetadata.h>
#include <media/NdkImage.h>
#include <media/NdkImageReader.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <atomic>
#include <cmath>
#include <string>
#include <vector>

namespace {

std::atomic<bool> gDisconnessa{false};
std::atomic<int> gErrore{0};

void onDisconnected(void*, ACameraDevice*) {
    gDisconnessa = true;
    fprintf(stderr, "PROVA: callback onDisconnected\n");
}
void onError(void*, ACameraDevice*, int errore) {
    gErrore = errore;
    fprintf(stderr, "PROVA: callback onError %d\n", errore);
}
void onSessioneChiusa(void*, ACameraCaptureSession*) {}
void onSessionePronta(void*, ACameraCaptureSession*) {}
void onSessioneAttiva(void*, ACameraCaptureSession*) {}

double adesso() {
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

uint8_t limita(int v) { return v < 0 ? 0 : v > 255 ? 255 : v; }

// Salva l'immagine YUV_420_888 come PPM e ne calcola luminanza media e deviazione.
bool salvaPpm(AImage* img, const char* percorso, double* media, double* dev, long* byte) {
    int32_t w = 0, h = 0;
    AImage_getWidth(img, &w);
    AImage_getHeight(img, &h);
    uint8_t *y, *u, *v;
    int ly, lu, lv, rsy, rsu, rsv, psu, psv;
    if (AImage_getPlaneData(img, 0, &y, &ly) != AMEDIA_OK || AImage_getPlaneData(img, 1, &u, &lu) != AMEDIA_OK ||
        AImage_getPlaneData(img, 2, &v, &lv) != AMEDIA_OK)
        return false;
    AImage_getPlaneRowStride(img, 0, &rsy);
    AImage_getPlaneRowStride(img, 1, &rsu);
    AImage_getPlaneRowStride(img, 2, &rsv);
    AImage_getPlanePixelStride(img, 1, &psu);
    AImage_getPlanePixelStride(img, 2, &psv);
    std::vector<uint8_t> rgb((size_t)w * h * 3);
    double somma = 0, somma2 = 0;
    for (int j = 0; j < h; j++) {
        for (int i = 0; i < w; i++) {
            int Y = y[j * rsy + i];
            int U = u[(j / 2) * rsu + (i / 2) * psu] - 128;
            int V = v[(j / 2) * rsv + (i / 2) * psv] - 128;
            uint8_t* p = &rgb[((size_t)j * w + i) * 3];
            p[0] = limita(Y + 1.402 * V);
            p[1] = limita(Y - 0.344136 * U - 0.714136 * V);
            p[2] = limita(Y + 1.772 * U);
            somma += Y;
            somma2 += (double)Y * Y;
        }
    }
    double n = (double)w * h;
    *media = somma / n;
    *dev = std::sqrt(std::max(0.0, somma2 / n - (*media) * (*media)));
    *byte = (long)rgb.size();
    FILE* f = fopen(percorso, "wb");
    if (!f) return false;
    fprintf(f, "P6\n%d %d\n255\n", w, h);
    fwrite(rgb.data(), 1, rgb.size(), f);
    fclose(f);
    printf("PROVA: FOTOGRAMMA %d %d media=%.1f dev=%.1f byte=%ld\n", w, h, *media, *dev, *byte);
    return true;
}

}  // namespace

int main(int argc, char** argv) {
    // Con l'uscita su file stdout e' a blocchi: lo script di prova deve vedere subito le righe.
    setvbuf(stdout, nullptr, _IOLBF, 0);
    std::string id, uscita;
    int larghezza = 640, altezza = 480, salta = 8, attesa = 20, resta = 0;
    std::string jpeg;  // --jpeg f.jpg: oltre all'anteprima, uno scatto JPEG della stessa dimensione
    bool elenco = false;
    for (int a = 1; a < argc; a++) {
        std::string s = argv[a];
        bool ha = a + 1 < argc;
        if (s == "--elenco") elenco = true;
        else if (s == "--id" && ha) id = argv[++a];
        else if (s == "--dimensione" && ha) sscanf(argv[++a], "%dx%d", &larghezza, &altezza);
        else if (s == "--salta" && ha) salta = atoi(argv[++a]);
        else if (s == "--attesa" && ha) attesa = atoi(argv[++a]);
        else if (s == "--resta" && ha) resta = atoi(argv[++a]);
        else if (s == "--uscita" && ha) uscita = argv[++a];
        else if (s == "--jpeg" && ha) jpeg = argv[++a];
        else {
            fprintf(stderr, "uso: %s --elenco | [--id ID] [--dimensione LxA] [--salta N] [--attesa S] [--resta S] [--jpeg f.jpg] --uscita f.ppm\n", argv[0]);
            return 2;
        }
    }

    // Servono thread binder nel processo: il lato consumatore del buffer queue dell'AImageReader sta qui e
    // cameraserver ci chiama in binder per ogni dequeueBuffer. Senza, ogni richiesta resta appesa (provato).
    ABinderProcess_setThreadPoolMaxThreadCount(2);
    ABinderProcess_startThreadPool();

    ACameraManager* mgr = ACameraManager_create();
    ACameraIdList* lista = nullptr;
    if (ACameraManager_getCameraIdList(mgr, &lista) != ACAMERA_OK || !lista) {
        printf("PROVA: ELENCO errore\n");
        return 3;
    }
    printf("PROVA: ELENCO %d", lista->numCameras);
    for (int i = 0; i < lista->numCameras; i++) printf(" %s", lista->cameraIds[i]);
    printf("\n");
    fflush(stdout);
    if (elenco) {
        ACameraManager_deleteCameraIdList(lista);
        ACameraManager_delete(mgr);
        return 0;
    }
    if (uscita.empty()) {
        fprintf(stderr, "manca --uscita\n");
        return 2;
    }
    if (id.empty() && lista->numCameras > 0) id = lista->cameraIds[0];
    bool trovata = false;
    for (int i = 0; i < lista->numCameras; i++) trovata |= id == lista->cameraIds[i];
    ACameraManager_deleteCameraIdList(lista);
    if (!trovata) {
        printf("PROVA: NESSUNA fotocamera%s\n", id.empty() ? "" : (" con id " + id).c_str());
        return 3;
    }

    // Caratteristiche: livello hardware e dimensioni YUV_420_888 offerte.
    ACameraMetadata* car = nullptr;
    if (ACameraManager_getCameraCharacteristics(mgr, id.c_str(), &car) != ACAMERA_OK) return 4;
    ACameraMetadata_const_entry e;
    if (ACameraMetadata_getConstEntry(car, ACAMERA_INFO_SUPPORTED_HARDWARE_LEVEL, &e) == ACAMERA_OK)
        printf("PROVA: livello hardware %d (4 = EXTERNAL)\n", e.data.u8[0]);
    if (ACameraMetadata_getConstEntry(car, ACAMERA_LENS_FACING, &e) == ACAMERA_OK)
        printf("PROVA: orientamento dell'obiettivo %d (2 = EXTERNAL)\n", e.data.u8[0]);
    bool dimensioneOk = false;
    printf("PROVA: dimensioni YUV_420_888:");
    if (ACameraMetadata_getConstEntry(car, ACAMERA_SCALER_AVAILABLE_STREAM_CONFIGURATIONS, &e) == ACAMERA_OK) {
        for (uint32_t i = 0; i + 3 < e.count; i += 4) {
            if (e.data.i32[i] == AIMAGE_FORMAT_YUV_420_888 && e.data.i32[i + 3] == 0) {
                printf(" %dx%d", e.data.i32[i + 1], e.data.i32[i + 2]);
                dimensioneOk |= e.data.i32[i + 1] == larghezza && e.data.i32[i + 2] == altezza;
            }
        }
    }
    printf("\n");
    ACameraMetadata_free(car);
    if (!dimensioneOk) fprintf(stderr, "PROVA: la dimensione %dx%d non e' fra quelle offerte, si prova lo stesso\n", larghezza, altezza);
    fflush(stdout);

    ACameraDevice_StateCallbacks cb = {nullptr, onDisconnected, onError};
    ACameraDevice* dev = nullptr;
    if (ACameraManager_openCamera(mgr, id.c_str(), &cb, &dev) != ACAMERA_OK || !dev) {
        printf("PROVA: apertura della fotocamera %s fallita\n", id.c_str());
        return 4;
    }

    AImageReader* lettore = nullptr;
    ANativeWindow* finestra = nullptr;
    if (AImageReader_new(larghezza, altezza, AIMAGE_FORMAT_YUV_420_888, 4, &lettore) != AMEDIA_OK ||
        AImageReader_getWindow(lettore, &finestra) != AMEDIA_OK)
        return 4;
    ACaptureSessionOutputContainer* contenitore = nullptr;
    ACaptureSessionOutput* uscitaSessione = nullptr;
    ACameraOutputTarget* bersaglio = nullptr;
    ACaptureRequest* richiesta = nullptr;
    ACameraCaptureSession* sessione = nullptr;
    ACaptureSessionOutputContainer_create(&contenitore);
    ACaptureSessionOutput_create(finestra, &uscitaSessione);
    ACaptureSessionOutputContainer_add(contenitore, uscitaSessione);
    AImageReader* lettoreJpeg = nullptr;
    ANativeWindow* finestraJpeg = nullptr;
    ACaptureSessionOutput* uscitaJpeg = nullptr;
    ACameraOutputTarget* bersaglioJpeg = nullptr;
    ACaptureRequest* richiestaJpeg = nullptr;
    if (!jpeg.empty()) {
        if (AImageReader_new(larghezza, altezza, AIMAGE_FORMAT_JPEG, 2, &lettoreJpeg) != AMEDIA_OK ||
            AImageReader_getWindow(lettoreJpeg, &finestraJpeg) != AMEDIA_OK)
            return 4;
        ACaptureSessionOutput_create(finestraJpeg, &uscitaJpeg);
        ACaptureSessionOutputContainer_add(contenitore, uscitaJpeg);
        ACameraOutputTarget_create(finestraJpeg, &bersaglioJpeg);
    }
    ACameraOutputTarget_create(finestra, &bersaglio);
    if (ACameraDevice_createCaptureRequest(dev, TEMPLATE_PREVIEW, &richiesta) != ACAMERA_OK) return 4;
    ACaptureRequest_addTarget(richiesta, bersaglio);
    ACameraCaptureSession_stateCallbacks scb = {nullptr, onSessioneChiusa, onSessionePronta, onSessioneAttiva};
    if (ACameraDevice_createCaptureSession(dev, contenitore, &scb, &sessione) != ACAMERA_OK) {
        printf("PROVA: sessione di cattura non creata\n");
        return 4;
    }
    if (ACameraCaptureSession_setRepeatingRequest(sessione, nullptr, 1, &richiesta, nullptr) != ACAMERA_OK) {
        printf("PROVA: richiesta ripetuta non accettata\n");
        return 4;
    }

    bool jpegRichiesto = false, jpegSalvato = false;
    int ricevuti = 0, rc = 5;
    double inizio = adesso(), primo = 0, fineResta = 0;
    bool salvato = false;
    while (true) {
        double t = adesso();
        if (gDisconnessa) break;
        if (!salvato && t - inizio > attesa) break;
        if (lettoreJpeg && !jpegSalvato && t - inizio > attesa) { printf("PROVA: JPEG: nessuno scatto entro %d s\n", attesa); break; }
        if (salvato && t > fineResta && (!lettoreJpeg || jpegSalvato || t - inizio > attesa)) break;
        AImage* img = nullptr;
        if (AImageReader_acquireNextImage(lettore, &img) != AMEDIA_OK || !img) {
            usleep(10000);
            continue;
        }
        ricevuti++;
        if (ricevuti == 1) primo = t;
        if (lettoreJpeg && !jpegRichiesto && ricevuti > salta) {
            // scatto con l'anteprima in corso, come fa un'app
            if (ACameraDevice_createCaptureRequest(dev, TEMPLATE_STILL_CAPTURE, &richiestaJpeg) == ACAMERA_OK) {
                ACaptureRequest_addTarget(richiestaJpeg, bersaglioJpeg);
                ACaptureRequest_addTarget(richiestaJpeg, bersaglio);
                if (ACameraCaptureSession_capture(sessione, nullptr, 1, &richiestaJpeg, nullptr) != ACAMERA_OK)
                    printf("PROVA: JPEG: scatto non accettato\n");
            }
            jpegRichiesto = true;
        }
        if (lettoreJpeg && jpegRichiesto && !jpegSalvato) {
            AImage* j = nullptr;
            if (AImageReader_acquireNextImage(lettoreJpeg, &j) == AMEDIA_OK && j) {
                uint8_t* dati = nullptr;
                int lung = 0;
                if (AImage_getPlaneData(j, 0, &dati, &lung) == AMEDIA_OK && lung > 2) {
                    FILE* f = fopen(jpeg.c_str(), "wb");
                    if (f) { fwrite(dati, 1, lung, f); fclose(f); }
                    printf("PROVA: JPEG %d byte, inizio %02x%02x\n", lung, dati[0], dati[1]);
                    jpegSalvato = true;
                }
                AImage_delete(j);
            }
        }
        if (!salvato && ricevuti > salta) {
            double media, dv;
            long byte;
            if (salvaPpm(img, uscita.c_str(), &media, &dv, &byte)) {
                salvato = true;
                rc = 0;
                fineResta = adesso() + resta;
            }
        }
        AImage_delete(img);
    }
    double durata = adesso() - (primo ? primo : inizio);
    if (ricevuti) printf("PROVA: RICEVUTI %d in %.1f s\n", ricevuti, durata);
    if (gDisconnessa) printf("PROVA: DISCONNESSA\n");
    if (!ricevuti && !gDisconnessa) printf("PROVA: nessun fotogramma entro %d s\n", attesa);
    fflush(stdout);

    if (!gDisconnessa) ACameraCaptureSession_stopRepeating(sessione);
    ACameraCaptureSession_close(sessione);
    ACaptureRequest_free(richiesta);
    ACameraOutputTarget_free(bersaglio);
    ACaptureSessionOutputContainer_free(contenitore);
    ACaptureSessionOutput_free(uscitaSessione);
    ACameraDevice_close(dev);
    AImageReader_delete(lettore);
    if (richiestaJpeg) ACaptureRequest_free(richiestaJpeg);
    if (bersaglioJpeg) ACameraOutputTarget_free(bersaglioJpeg);
    if (uscitaJpeg) ACaptureSessionOutput_free(uscitaJpeg);
    if (lettoreJpeg) AImageReader_delete(lettoreJpeg);
    ACameraManager_delete(mgr);
    if (gDisconnessa && rc == 5 && ricevuti) rc = 0;
    return rc;
}
