// Prova fuori linea del filtro d'ingresso dell'HAL audio (binario M5): legge un WAV PCM a 16 bit, lo passa a blocchi
// dentro InputOpenFilter (lo STESSO file di codice dell'HAL, estratto dalla patch da prova-filtro-apertura.sh) come se
// il dispositivo fosse stato aperto all'inizio del file, e scrive il WAV filtrato.
// uso: filtro-apertura <ingresso.wav> <uscita.wav> [blocco in frame, predefinito 1024]
// Stampa "SILENZIATI_MS: <n>" (frame consegnati come silenzio / frequenza) e, se il filtro ha segnalato la fine di un
// silenziamento, "FINE_SILENZIAMENTO_MS: <n>".
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "core-impl/InputOpenFilter.h"

using aidl::android::hardware::audio::core::InputOpenFilter;

static bool leggi(const char* path, std::vector<uint8_t>* tutto) {
    FILE* f = fopen(path, "rb");
    if (!f) return false;
    uint8_t b[65536];
    size_t n;
    while ((n = fread(b, 1, sizeof b, f)) > 0) tutto->insert(tutto->end(), b, b + n);
    fclose(f);
    return true;
}

int main(int argc, char** argv) {
    if (argc < 3) {
        fprintf(stderr, "uso: %s <ingresso.wav> <uscita.wav> [blocco in frame]\n", argv[0]);
        return 2;
    }
    const size_t blocco = argc > 3 ? strtoul(argv[3], nullptr, 10) : 1024;
    std::vector<uint8_t> d;
    if (!leggi(argv[1], &d) || d.size() < 44 || memcmp(d.data(), "RIFF", 4) || memcmp(d.data() + 8, "WAVE", 4)) {
        fprintf(stderr, "non e' un WAV: %s\n", argv[1]);
        return 2;
    }
    unsigned ch = 0, rate = 0, bits = 0;
    size_t dataPos = 0, dataLen = 0;
    for (size_t pos = 12; pos + 8 <= d.size();) {
        uint32_t n;
        memcpy(&n, &d[pos + 4], 4);
        if (!memcmp(&d[pos], "fmt ", 4)) {
            uint16_t c, b;
            uint32_t r;
            memcpy(&c, &d[pos + 10], 2);
            memcpy(&r, &d[pos + 12], 4);
            memcpy(&b, &d[pos + 22], 2);
            ch = c;
            rate = r;
            bits = b;
        } else if (!memcmp(&d[pos], "data", 4)) {
            dataPos = pos + 8;
            dataLen = std::min<size_t>(n, d.size() - dataPos);
            break;
        }
        pos += 8 + n + (n & 1);
    }
    if (bits != 16 || ch == 0 || dataPos == 0) {
        fprintf(stderr, "serve un WAV PCM a 16 bit (canali=%u bit=%u)\n", ch, bits);
        return 2;
    }
    const size_t frames = dataLen / (2 * ch);
    InputOpenFilter filtro;
    filtro.open(rate, ch, InputOpenFilter::Format::S16);
    for (size_t f = 0; f < frames; f += blocco) {
        const size_t n = std::min(blocco, frames - f);
        filtro.process(&d[dataPos + f * 2 * ch], n);
        size_t muti = 0;
        if (filtro.consumeMuteReport(&muti)) printf("FINE_SILENZIAMENTO_MS: %zu\n", muti * 1000 / rate);
    }
    printf("SILENZIATI_MS: %zu\n", filtro.mutedFrames() * 1000 / rate);
    FILE* o = fopen(argv[2], "wb");
    if (!o) return 2;
    fwrite(d.data(), 1, dataPos + frames * 2 * ch, o);  // intestazione originale (dimensioni invariate) + dati filtrati
    fclose(o);
    return 0;
}
