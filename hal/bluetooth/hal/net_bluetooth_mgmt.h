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
 * Differenze (vedi hal/bluetooth/LEGGIMI.md, sezione "HAL"):
 *  - l'attesa dell'adattatore ha un tempo massimo e si puo' annullare (l'originale aspetta per sempre
 *    sul thread dei binder);
 *  - vengono visti anche i controller "non configurati" (HCI_UNCONFIGURED);
 *  - l'apertura del canale utente riprova se il kernel risponde EBUSY (setup ancora in corso);
 *  - waitAnyAdapter(): aspetta che compaia un qualunque adattatore (serve a service.cpp).
 */

#pragma once

#include <unistd.h>

#include <atomic>

namespace aidl::android::hardware::bluetooth::impl {

class NetBluetoothMgmt {
  public:
    NetBluetoothMgmt() {}
    ~NetBluetoothMgmt() {
        if (rfkill_fd_ >= 0) ::close(rfkill_fd_);
        if (bt_fd_ >= 0) ::close(bt_fd_);
    }

    // Aspetta (al piu' timeout_ms; < 0 = senza limite; si ferma se *annulla diventa true) che il
    // kernel abbia pronto un adattatore HCI (setup, firmware compreso, finito) e ne ritorna
    // l'indice; -1 se scade, se e' annullata o se il Bluetooth non e' nel kernel.
    static int waitAnyAdapter(int timeout_ms, const std::atomic<bool>* annulla = nullptr);

    // Sblocca la radio, aspetta l'adattatore e apre il canale utente HCI. Ritorna il descrittore
    // (>= 0) o -1.
    int openHci(int hci_interface, int timeout_ms, const std::atomic<bool>* annulla = nullptr);
    void closeHci();

  private:
    int openRfkill();
    int rfkill(int block);

    // Index of the first rfkill device of type bluetooth.
    int rfkill_bt_index_{-1};
    // File descriptor opened to /dev/rfkill.
    int rfkill_fd_{-1};
    // File descriptor opened to the bluetooth user channel.
    int bt_fd_{-1};
};

}  // namespace aidl::android::hardware::bluetooth::impl
