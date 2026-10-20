#include "win_audio.h"

#include <windows.h>

#include <initguid.h>

#include <audioclient.h>
#include <mmdeviceapi.h>
#include <propkeydef.h>
#include <propsys.h>
#include <functiondiscoverykeys_devpkey.h>

#include <atomic>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <mutex>
#include <thread>
#include <vector>

namespace {

constexpr int kTargetRate = 16000;

// Captures the default output device's mix (WASAPI loopback), downmixed to mono PCM16 at 16 kHz.
class LoopbackCapture {
 public:
  std::string Start(const std::string& device_id) {
    if (running_) return "";
    device_id_ = Widen(device_id);
    running_ = true;
    std::string error;
    std::mutex m;
    std::condition_variable_any cv;
    bool ready = false;
    thread_ = std::thread([&] {
      std::string e = Run([&] {
        std::lock_guard<std::mutex> l(m);
        ready = true;
        cv.notify_all();
      });
      if (!e.empty()) {
        std::lock_guard<std::mutex> l(m);
        error = e;
        ready = true;
        running_ = false;
        cv.notify_all();
      }
    });
    std::unique_lock<std::mutex> l(m);
    cv.wait(l, [&] { return ready; });
    if (!error.empty()) {
      l.unlock();
      if (thread_.joinable()) thread_.join();
    }
    return error;
  }

  void Stop() {
    running_ = false;
    if (thread_.joinable()) thread_.join();
  }

  std::vector<uint8_t> Take() {
    std::lock_guard<std::mutex> l(buf_mutex_);
    std::vector<uint8_t> out;
    out.swap(buf_);
    return out;
  }

 private:
  template <typename F>
  std::string Run(F on_ready) {
    HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    bool com = SUCCEEDED(hr);
    std::string err = Capture(on_ready);
    if (com) CoUninitialize();
    return err;
  }

  template <typename F>
  std::string Capture(F on_ready) {
    IMMDeviceEnumerator* enumerator = nullptr;
    IMMDevice* device = nullptr;
    IAudioClient* client = nullptr;
    IAudioCaptureClient* capture = nullptr;
    WAVEFORMATEX* fmt = nullptr;
    std::string err;

    auto fail = [&](const char* what, HRESULT h) {
      char b[96];
      snprintf(b, sizeof b, "%s (0x%08lX)", what, static_cast<unsigned long>(h));
      return std::string(b);
    };

    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                  __uuidof(IMMDeviceEnumerator), reinterpret_cast<void**>(&enumerator));
    if (FAILED(hr)) return fail("MMDeviceEnumerator", hr);
    hr = device_id_.empty() ? enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device)
                            : enumerator->GetDevice(device_id_.c_str(), &device);
    if (FAILED(hr)) { enumerator->Release(); return fail(device_id_.empty() ? "GetDefaultAudioEndpoint" : "GetDevice", hr); }
    hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, reinterpret_cast<void**>(&client));
    if (FAILED(hr)) { device->Release(); enumerator->Release(); return fail("Activate", hr); }
    hr = client->GetMixFormat(&fmt);
    if (FAILED(hr)) err = fail("GetMixFormat", hr);

    bool is_float = false;
    if (err.empty()) {
      if (fmt->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) {
        is_float = true;
      } else if (fmt->wFormatTag == WAVE_FORMAT_EXTENSIBLE) {
        auto* ex = reinterpret_cast<WAVEFORMATEXTENSIBLE*>(fmt);
        is_float = ex->SubFormat == KSDATAFORMAT_SUBTYPE_IEEE_FLOAT;
      }
      hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK, 2000000, 0, fmt, nullptr);
      if (FAILED(hr)) err = fail("Initialize loopback", hr);
    }
    if (err.empty()) {
      hr = client->GetService(__uuidof(IAudioCaptureClient), reinterpret_cast<void**>(&capture));
      if (FAILED(hr)) err = fail("GetService", hr);
    }
    if (err.empty()) {
      hr = client->Start();
      if (FAILED(hr)) err = fail("Start", hr);
    }
    if (!err.empty()) {
      if (fmt) CoTaskMemFree(fmt);
      if (capture) capture->Release();
      client->Release();
      device->Release();
      enumerator->Release();
      return err;
    }
    on_ready();

    const int channels = fmt->nChannels;
    const int bits = fmt->wBitsPerSample;
    const double ratio = static_cast<double>(fmt->nSamplesPerSec) / kTargetRate;
    double pos = 0;
    std::vector<float> mono;

    while (running_) {
      Sleep(10);
      UINT32 packet = 0;
      while (running_ && SUCCEEDED(capture->GetNextPacketSize(&packet)) && packet > 0) {
        BYTE* data = nullptr;
        UINT32 frames = 0;
        DWORD flags = 0;
        if (FAILED(capture->GetBuffer(&data, &frames, &flags, nullptr, nullptr))) break;
        mono.assign(frames, 0.0f);
        if (!(flags & AUDCLNT_BUFFERFLAGS_SILENT)) {
          for (UINT32 i = 0; i < frames; ++i) {
            float sum = 0;
            for (int c = 0; c < channels; ++c) {
              if (is_float && bits == 32) {
                sum += reinterpret_cast<const float*>(data)[i * channels + c];
              } else if (bits == 16) {
                sum += reinterpret_cast<const int16_t*>(data)[i * channels + c] / 32768.0f;
              }
            }
            mono[i] = sum / channels;
          }
        }
        capture->ReleaseBuffer(frames);

        std::vector<uint8_t> out;
        while (pos < frames) {
          size_t i = static_cast<size_t>(pos);
          float a = mono[i];
          float b = (i + 1 < frames) ? mono[i + 1] : a;
          float v = a + (b - a) * static_cast<float>(pos - i);
          int s = static_cast<int>(std::lround(v * 32767.0f));
          if (s > 32767) s = 32767;
          if (s < -32768) s = -32768;
          out.push_back(static_cast<uint8_t>(s & 0xFF));
          out.push_back(static_cast<uint8_t>((s >> 8) & 0xFF));
          pos += ratio;
        }
        pos -= frames;
        std::lock_guard<std::mutex> l(buf_mutex_);
        buf_.insert(buf_.end(), out.begin(), out.end());
        // never let an unread buffer grow without bound (~30 s)
        if (buf_.size() > kTargetRate * 2 * 30) buf_.erase(buf_.begin(), buf_.end() - kTargetRate * 2 * 30);
      }
    }

    client->Stop();
    CoTaskMemFree(fmt);
    capture->Release();
    client->Release();
    device->Release();
    enumerator->Release();
    return "";
  }

  static std::wstring Widen(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    std::wstring w(n, 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), n);
    return w;
  }

  std::wstring device_id_;
  std::atomic<bool> running_{false};
  std::thread thread_;
  std::mutex buf_mutex_;
  std::vector<uint8_t> buf_;
};

std::string Narrow(const wchar_t* w) {
  if (!w || !*w) return "";
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
  std::string out(n - 1, 0);
  WideCharToMultiByte(CP_UTF8, 0, w, -1, out.data(), n, nullptr, nullptr);
  return out;
}

// Active playback devices (speakers, headphones, HDMI...) as [{id, name}].
flutter::EncodableList ListRenderDevices() {
  using flutter::EncodableMap;
  using flutter::EncodableValue;
  flutter::EncodableList out;
  IMMDeviceEnumerator* enumerator = nullptr;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator),
                              reinterpret_cast<void**>(&enumerator)))) {
    return out;
  }
  IMMDeviceCollection* devices = nullptr;
  if (SUCCEEDED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &devices))) {
    UINT count = 0;
    devices->GetCount(&count);
    for (UINT i = 0; i < count; ++i) {
      IMMDevice* dev = nullptr;
      if (FAILED(devices->Item(i, &dev))) continue;
      LPWSTR id = nullptr;
      IPropertyStore* props = nullptr;
      std::string name;
      if (SUCCEEDED(dev->OpenPropertyStore(STGM_READ, &props))) {
        PROPVARIANT v;
        PropVariantInit(&v);
        if (SUCCEEDED(props->GetValue(PKEY_Device_FriendlyName, &v)) && v.vt == VT_LPWSTR) name = Narrow(v.pwszVal);
        PropVariantClear(&v);
        props->Release();
      }
      if (SUCCEEDED(dev->GetId(&id))) {
        EncodableMap m;
        m[EncodableValue("id")] = EncodableValue(Narrow(id));
        m[EncodableValue("name")] = EncodableValue(name);
        out.push_back(EncodableValue(m));
        CoTaskMemFree(id);
      }
      dev->Release();
    }
    devices->Release();
  }
  enumerator->Release();
  return out;
}

LoopbackCapture g_capture;

}  // namespace

void RegisterWinAudio(flutter::BinaryMessenger* messenger) {
  using flutter::EncodableValue;
  static auto channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "lt/winaudio", &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const flutter::MethodCall<EncodableValue>& call,
                                   std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
    if (call.method_name() == "start") {
      std::string device_id;
      if (const auto* arg = std::get_if<std::string>(call.arguments())) device_id = *arg;
      std::string e = g_capture.Start(device_id);
      if (e.empty()) result->Success(EncodableValue(true));
      else result->Error("loopback", e);
    } else if (call.method_name() == "stop") {
      g_capture.Stop();
      result->Success();
    } else if (call.method_name() == "devices") {
      result->Success(EncodableValue(ListRenderDevices()));
    } else if (call.method_name() == "read") {
      result->Success(EncodableValue(g_capture.Take()));
    } else {
      result->NotImplemented();
    }
  });
}
