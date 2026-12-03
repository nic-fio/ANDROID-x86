// HAL sensori AIDL (android.hardware.sensors.ISensors) sui sensori IIO. Un solo thread legge
// (polling) i file sysfs dei sensori accesi e scrive gli eventi nella coda FMQ. Struttura delle
// chiamate AIDL ripresa dall'HAL di esempio di AOSP (hardware/interfaces/sensors/aidl/default,
// Apache-2.0), senza i sensori finti e senza wake lock (nessun sensore e' di tipo "wake-up").
#pragma once

#include <aidl/android/hardware/common/fmq/SynchronizedReadWrite.h>
#include <aidl/android/hardware/sensors/BnSensors.h>
#include <fmq/AidlMessageQueue.h>

#include <condition_variable>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

#include "logica/Lettore.h"
#include "logica/Sensori.h"

namespace aidl::android::hardware::sensors {

class SensoriHal : public BnSensors {
  public:
    SensoriHal(std::vector<chuwi::sensori::SensoreDescr> sensori, const chuwi::sensori::Proprieta& prop);
    ~SensoriHal() override;

    ::ndk::ScopedAStatus activate(int32_t in_sensorHandle, bool in_enabled) override;
    ::ndk::ScopedAStatus batch(int32_t in_sensorHandle, int64_t in_samplingPeriodNs,
                               int64_t in_maxReportLatencyNs) override;
    ::ndk::ScopedAStatus configDirectReport(int32_t in_sensorHandle, int32_t in_channelHandle,
                                            ISensors::RateLevel in_rate, int32_t* _aidl_return) override;
    ::ndk::ScopedAStatus flush(int32_t in_sensorHandle) override;
    ::ndk::ScopedAStatus getSensorsList(std::vector<SensorInfo>* _aidl_return) override;
    ::ndk::ScopedAStatus initialize(
            const ::aidl::android::hardware::common::fmq::MQDescriptor<
                    Event, ::aidl::android::hardware::common::fmq::SynchronizedReadWrite>& in_eventQueueDescriptor,
            const ::aidl::android::hardware::common::fmq::MQDescriptor<
                    int32_t, ::aidl::android::hardware::common::fmq::SynchronizedReadWrite>& in_wakeLockDescriptor,
            const std::shared_ptr<ISensorsCallback>& in_sensorsCallback) override;
    ::ndk::ScopedAStatus injectSensorData(const Event& in_event) override;
    ::ndk::ScopedAStatus registerDirectChannel(const ISensors::SharedMemInfo& in_mem, int32_t* _aidl_return) override;
    ::ndk::ScopedAStatus setOperationMode(ISensors::OperationMode in_mode) override;
    ::ndk::ScopedAStatus unregisterDirectChannel(int32_t in_channelHandle) override;

  private:
    struct Voce {
        chuwi::sensori::SensoreDescr descr;
        SensorInfo info;
        std::unique_ptr<chuwi::sensori::Lettore> lettore;
        chuwi::sensori::Matrice matrice;  // sensore -> riferimento naturale; ricalcolata a ogni accensione
        bool attivo = false;
        int64_t periodoNs = 0;
        int64_t ultimoNs = 0;
        bool haUltimaLuce = false;
        float ultimaLuce = 0;
    };

    void ciclo();
    // Rilegge proprieta' e orientamento del pannello e ricalcola la matrice di ogni sensore a vettore:
    // all'accensione (forza) e ogni 2 s mentre sono accesi, perche' il framework puo' tenere il
    // sensore acceso a lungo (altri client) e le proprieta' di correzione devono valere subito.
    // Con mMutex preso.
    void aggiornaMatrici(bool forza, bool soloAttivi);
    void scrivi(const std::vector<Event>& eventi);  // con mMutex preso
    static int64_t adesso();

    const chuwi::sensori::Proprieta& mProp;
    std::vector<Voce> mVoci;  // handle = indice + 1

    int mRotazioneDrm = 0;  // ultima lettura del pannello da DRM
    int64_t mUltimaLetturaDrmNs = 0;
    int64_t mUltimaConfigNs = 0;

    std::mutex mMutex;
    std::condition_variable mCv;
    bool mFine = false;
    std::thread mThread;

    std::unique_ptr<::android::AidlMessageQueue<Event, ::aidl::android::hardware::common::fmq::SynchronizedReadWrite>>
            mCodaEventi;
    std::unique_ptr<::android::AidlMessageQueue<int32_t, ::aidl::android::hardware::common::fmq::SynchronizedReadWrite>>
            mCodaWakeLock;
    ::android::hardware::EventFlag* mFlagCoda = nullptr;
    std::shared_ptr<ISensorsCallback> mCallback;
};

}  // namespace aidl::android::hardware::sensors
