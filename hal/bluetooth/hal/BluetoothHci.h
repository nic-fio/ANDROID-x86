/*
 * Copyright 2022 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

/*
 * CHUWI-ANDROID: derivato da hardware/interfaces/bluetooth/aidl/default (AOSP, android17-release).
 * HAL Bluetooth sul canale utente del socket HCI di Linux. Differenze dall'originale (vedi
 * hal/bluetooth/LEGGIMI.md, sezione "HAL"): un client che si ripresenta senza aver chiuso (processo
 * Bluetooth riavviato) non e' piu' un errore, l'attesa dell'adattatore e' limitata e annullabile, gli
 * errori di apertura non proseguono come se niente fosse, niente ripiego su /dev/hvc5 (cuttlefish),
 * niente abort() su pacchetti inattesi. Se il controller sparisce (EPIPE sul canale utente) l'HAL non
 * abortisce: chiude in ordine e termina con codice 0 (vedi controllerSparito()).
 */

#pragma once

#include <hal/ffi.h>

#include <unistd.h>

#include <atomic>
#include <cerrno>
#include <functional>
#include <memory>
#include <mutex>

#include "async_fd_watcher.h"
#include "h4_protocol.h"
#include "net_bluetooth_mgmt.h"

namespace aidl::android::hardware::bluetooth::impl {

// H4Protocol di AOSP con una lettura che non abortisce: H4Protocol::OnDataReady() chiama
// LOG_ALWAYS_FATAL se read() risponde EPIPE, che e' proprio cio' che fa il kernel quando il
// controller sparisce (ad esempio ri-registrato da btusb al risveglio da sospensione). Qui la
// lettura e' nostra (il pacchettizzatore resta quello di AOSP) e la sparizione e' una notifica.
class H4Sicuro : public ::android::hardware::bluetooth::hci::H4Protocol {
  public:
    using H4Protocol::H4Protocol;

    // Ritorna false quando il controller non c'e' piu' (fine del flusso o errore diverso da
    // "riprova"); in quel caso non ha consegnato nulla.
    bool leggi(int fd) {
        uint8_t buffer[kMaxLettura];
        ssize_t n = TEMP_FAILURE_RETRY(read(fd, buffer, sizeof(buffer)));
        if (n == 0) return false;
        if (n < 0) return errno == EAGAIN || errno == EWOULDBLOCK;
        SendDataToPacketizer(buffer, n);
        return true;
    }

  private:
    // Come in AOSP: una sola lettura per pacchetto, con un buffer da 64 KiB (ACL ha lunghezza a 2 byte).
    static constexpr size_t kMaxLettura = 64 * 1024;
};

class BluetoothHci : public hal::IBluetoothHci {
  public:
    BluetoothHci() {}

    void initialize(const std::shared_ptr<hal::IBluetoothHciCallbacks>& cb) override;

    void sendHciCommand(const std::vector<uint8_t>& packet) override;

    void sendAclData(const std::vector<uint8_t>& packet) override;

    void sendScoData(const std::vector<uint8_t>& packet) override;

    void sendIsoData(const std::vector<uint8_t>& packet) override;

    void close() override;

    void clientDied() override;

  private:
    int mFd{-1};
    std::shared_ptr<hal::IBluetoothHciCallbacks> mCb = nullptr;

    std::shared_ptr<H4Sicuro> mH4;

    ::android::hardware::bluetooth::async::AsyncFdWatcher mFdWatcher;

    void send(::android::hardware::bluetooth::hci::PacketType type,
              const std::vector<uint8_t>& packet);
    // Ferma il watcher e chiude l'adattatore e la gestione; non tocca lo stato.
    void closeSession();
    // Il controller e' sparito (letto dal watcher): chiude la sessione e termina il processo, vedi .cpp.
    void controllerSparito();
    std::unique_ptr<NetBluetoothMgmt> management_{};

    // Un solo initialize alla volta; un nuovo initialize ferma quello ancora in attesa (mAnnulla).
    std::mutex mInitMutex;
    std::atomic<bool> mAnnulla{false};

    // Don't close twice or open before close is complete
    std::mutex mStateMutex;
    enum class HalState {
        READY,
        INITIALIZING,
        ONE_CLIENT,
        CLOSING,
    } mState{HalState::READY};
};

}  // namespace aidl::android::hardware::bluetooth::impl
