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
 * niente abort() su pacchetti inattesi.
 */

#pragma once

#include <hal/ffi.h>

#include <atomic>
#include <memory>
#include <mutex>

#include "async_fd_watcher.h"
#include "h4_protocol.h"
#include "net_bluetooth_mgmt.h"

namespace aidl::android::hardware::bluetooth::impl {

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

    std::shared_ptr<::android::hardware::bluetooth::hci::H4Protocol> mH4;

    ::android::hardware::bluetooth::async::AsyncFdWatcher mFdWatcher;

    void send(::android::hardware::bluetooth::hci::PacketType type,
              const std::vector<uint8_t>& packet);
    // Ferma il watcher e chiude l'adattatore e la gestione; non tocca lo stato.
    void closeSession();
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
