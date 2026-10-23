#include "win_ocr.h"

#include <windows.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Globalization.h>
#include <winrt/Windows.Graphics.Imaging.h>
#include <winrt/Windows.Media.Ocr.h>
#include <winrt/Windows.Storage.Streams.h>

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using flutter::MethodCall;
using flutter::MethodResult;

constexpr UINT kMsgOcrResult = WM_USER + 201;

HWND g_window_handle = nullptr;

struct OcrCallbackTask {
  std::unique_ptr<MethodResult<EncodableValue>> result;
  EncodableValue value;
};

std::mutex g_engine_mutex;
std::unordered_map<std::string, std::shared_ptr<winrt::Windows::Media::Ocr::OcrEngine>> g_engine_cache;

winrt::Windows::Media::Ocr::OcrEngine GetOrCreateEngine(const std::string& lang_tag) {
  std::lock_guard<std::mutex> lock(g_engine_mutex);
  auto it = g_engine_cache.find(lang_tag);
  if (it != g_engine_cache.end() && it->second != nullptr) {
    return *(it->second);
  }

  winrt::Windows::Media::Ocr::OcrEngine engine{ nullptr };
  if (!lang_tag.empty()) {
    try {
      winrt::Windows::Globalization::Language lang(winrt::to_hstring(lang_tag));
      if (winrt::Windows::Media::Ocr::OcrEngine::IsLanguageSupported(lang)) {
        engine = winrt::Windows::Media::Ocr::OcrEngine::TryCreateFromLanguage(lang);
      }
    } catch (...) {
      engine = nullptr;
    }
  }

  if (!engine) {
    try {
      engine = winrt::Windows::Media::Ocr::OcrEngine::TryCreateFromUserProfileLanguages();
    } catch (...) {
      engine = nullptr;
    }
  }

  if (!engine) {
    try {
      auto langs = winrt::Windows::Media::Ocr::OcrEngine::AvailableRecognizerLanguages();
      if (langs.Size() > 0) {
        engine = winrt::Windows::Media::Ocr::OcrEngine::TryCreateFromLanguage(langs.GetAt(0));
      }
    } catch (...) {
      engine = nullptr;
    }
  }

  if (engine) {
    g_engine_cache[lang_tag] = std::make_shared<winrt::Windows::Media::Ocr::OcrEngine>(engine);
  }
  return engine;
}

EncodableMap PerformScreenCaptureAndOcr(int x, int y, int width, int height, const std::string& lang_tag) {
  EncodableMap response;
  if (width <= 0 || height <= 0) {
    response[EncodableValue("success")] = EncodableValue(false);
    response[EncodableValue("error")] = EncodableValue("Kích thước vùng chụp không hợp lệ");
    return response;
  }

  try {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
  } catch (...) {
    // Apartment might already be initialized for this thread
  }

  auto engine = GetOrCreateEngine(lang_tag);
  if (!engine) {
    response[EncodableValue("success")] = EncodableValue(false);
    response[EncodableValue("error")] = EncodableValue("Không tìm thấy mô hình Windows OCR phù hợp");
    return response;
  }

  HDC hdcScreen = GetDC(NULL);
  if (!hdcScreen) {
    response[EncodableValue("success")] = EncodableValue(false);
    response[EncodableValue("error")] = EncodableValue("Không thể truy cập Device Context của màn hình");
    return response;
  }

  HDC hdcMem = CreateCompatibleDC(hdcScreen);
  HBITMAP hBitmap = CreateCompatibleBitmap(hdcScreen, width, height);
  HGDIOBJ hOldBitmap = SelectObject(hdcMem, hBitmap);

  // Capture screen region
  BitBlt(hdcMem, 0, 0, width, height, hdcScreen, x, y, SRCCOPY);

  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width;
  bmi.bmiHeader.biHeight = -height;  // top-down DIB
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  std::vector<uint8_t> pixels(static_cast<size_t>(width) * height * 4);
  int linesRead = GetDIBits(hdcMem, hBitmap, 0, height, pixels.data(), &bmi, DIB_RGB_COLORS);

  SelectObject(hdcMem, hOldBitmap);
  DeleteObject(hBitmap);
  DeleteDC(hdcMem);
  ReleaseDC(NULL, hdcScreen);

  if (linesRead == 0) {
    response[EncodableValue("success")] = EncodableValue(false);
    response[EncodableValue("error")] = EncodableValue("Lỗi đọc dữ liệu điểm ảnh (GetDIBits)");
    return response;
  }

  try {
    winrt::Windows::Storage::Streams::DataWriter writer;
    writer.WriteBytes(winrt::array_view<const uint8_t>(pixels.data(), pixels.data() + pixels.size()));
    winrt::Windows::Storage::Streams::IBuffer buffer = writer.DetachBuffer();

    auto softwareBitmap = winrt::Windows::Graphics::Imaging::SoftwareBitmap::CreateCopyFromBuffer(
        buffer,
        winrt::Windows::Graphics::Imaging::BitmapPixelFormat::Bgra8,
        width,
        height,
        winrt::Windows::Graphics::Imaging::BitmapAlphaMode::Premultiplied);

    auto ocrResult = engine.RecognizeAsync(softwareBitmap).get();

    std::string fullText = winrt::to_string(ocrResult.Text());
    EncodableList lines;
    for (auto const& line : ocrResult.Lines()) {
      lines.push_back(EncodableValue(winrt::to_string(line.Text())));
    }

    response[EncodableValue("success")] = EncodableValue(true);
    response[EncodableValue("text")] = EncodableValue(fullText);
    response[EncodableValue("lines")] = EncodableValue(lines);
  } catch (const winrt::hresult_error& ex) {
    response[EncodableValue("success")] = EncodableValue(false);
    response[EncodableValue("error")] = EncodableValue(winrt::to_string(ex.message()));
  } catch (const std::exception& ex) {
    response[EncodableValue("success")] = EncodableValue(false);
    response[EncodableValue("error")] = EncodableValue(std::string(ex.what()));
  } catch (...) {
    response[EncodableValue("success")] = EncodableValue(false);
    response[EncodableValue("error")] = EncodableValue("Ngoại lệ không xác định khi nhận diện OCR");
  }

  return response;
}

EncodableList GetAvailableLanguagesNative() {
  EncodableList list;
  try {
    winrt::init_apartment(winrt::apartment_type::multi_threaded);
  } catch (...) {}

  try {
    auto langs = winrt::Windows::Media::Ocr::OcrEngine::AvailableRecognizerLanguages();
    for (auto const& lang : langs) {
      EncodableMap item;
      item[EncodableValue("tag")] = EncodableValue(winrt::to_string(lang.LanguageTag()));
      item[EncodableValue("name")] = EncodableValue(winrt::to_string(lang.DisplayName()));
      list.push_back(EncodableValue(item));
    }
  } catch (...) {}
  return list;
}

}  // namespace

void RegisterWinOcr(flutter::BinaryMessenger* messenger, HWND window_handle) {
  g_window_handle = window_handle;

  static auto channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "lt/win_ocr", &flutter::StandardMethodCodec::GetInstance());

  channel->SetMethodCallHandler([](const MethodCall<EncodableValue>& call,
                                   std::unique_ptr<MethodResult<EncodableValue>> result) {
    if (call.method_name() == "captureAndOcr") {
      int x = 0, y = 0, width = 0, height = 0;
      std::string language;

      if (const auto* args = std::get_if<EncodableMap>(call.arguments())) {
        double clientX = 0, clientY = 0, clientW = 0, clientH = 0, scale = 1.0;
        bool hasClientCoords = false;

        auto itClientX = args->find(EncodableValue("client_x"));
        if (itClientX != args->end()) {
          hasClientCoords = true;
          if (const auto* valDouble = std::get_if<double>(&itClientX->second)) clientX = *valDouble;
          else if (const auto* valInt = std::get_if<int>(&itClientX->second)) clientX = *valInt;
        }

        auto itClientY = args->find(EncodableValue("client_y"));
        if (itClientY != args->end()) {
          if (const auto* valDouble = std::get_if<double>(&itClientY->second)) clientY = *valDouble;
          else if (const auto* valInt = std::get_if<int>(&itClientY->second)) clientY = *valInt;
        }

        auto itClientW = args->find(EncodableValue("client_w"));
        if (itClientW != args->end()) {
          if (const auto* valDouble = std::get_if<double>(&itClientW->second)) clientW = *valDouble;
          else if (const auto* valInt = std::get_if<int>(&itClientW->second)) clientW = *valInt;
        }

        auto itClientH = args->find(EncodableValue("client_h"));
        if (itClientH != args->end()) {
          if (const auto* valDouble = std::get_if<double>(&itClientH->second)) clientH = *valDouble;
          else if (const auto* valInt = std::get_if<int>(&itClientH->second)) clientH = *valInt;
        }

        auto itScale = args->find(EncodableValue("scale"));
        if (itScale != args->end()) {
          if (const auto* valDouble = std::get_if<double>(&itScale->second)) scale = *valDouble;
          else if (const auto* valInt = std::get_if<int>(&itScale->second)) scale = *valInt;
        }

        auto itLang = args->find(EncodableValue("language"));
        if (itLang != args->end()) {
          if (const auto* valStr = std::get_if<std::string>(&itLang->second)) language = *valStr;
        }

        if (hasClientCoords && g_window_handle != nullptr && clientW > 0 && clientH > 0) {
          UINT dpi = GetDpiForWindow(g_window_handle);
          double effectiveScale = (dpi > 0) ? (static_cast<double>(dpi) / 96.0) : scale;
          if (effectiveScale <= 0) effectiveScale = 1.0;

          POINT pt = {
              static_cast<LONG>(clientX * effectiveScale),
              static_cast<LONG>(clientY * effectiveScale)
          };
          ClientToScreen(g_window_handle, &pt);

          // Inset 5px inside to strictly avoid window borders or top bars:
          x = pt.x + 5;
          y = pt.y + 5;
          width = static_cast<int>(clientW * effectiveScale) - 10;
          height = static_cast<int>(clientH * effectiveScale) - 10;
        } else {
          // Fallback to absolute coordinates if provided
          auto itX = args->find(EncodableValue("x"));
          if (itX != args->end()) {
            if (const auto* val = std::get_if<int>(&itX->second)) x = *val;
            else if (const auto* valDouble = std::get_if<double>(&itX->second)) x = static_cast<int>(*valDouble);
          }
          auto itY = args->find(EncodableValue("y"));
          if (itY != args->end()) {
            if (const auto* val = std::get_if<int>(&itY->second)) y = *val;
            else if (const auto* valDouble = std::get_if<double>(&itY->second)) y = static_cast<int>(*valDouble);
          }
          auto itW = args->find(EncodableValue("width"));
          if (itW != args->end()) {
            if (const auto* val = std::get_if<int>(&itW->second)) width = *val;
            else if (const auto* valDouble = std::get_if<double>(&itW->second)) width = static_cast<int>(*valDouble);
          }
          auto itH = args->find(EncodableValue("height"));
          if (itH != args->end()) {
            if (const auto* val = std::get_if<int>(&itH->second)) height = *val;
            else if (const auto* valDouble = std::get_if<double>(&itH->second)) height = static_cast<int>(*valDouble);
          }
        }
      }

      // Run screen capture and OCR on a background thread so UI thread is never blocked.
      std::thread([x, y, width, height, language, res = std::move(result)]() mutable {
        EncodableMap ocrResult = PerformScreenCaptureAndOcr(x, y, width, height, language);

        if (g_window_handle != nullptr) {
          auto* task = new OcrCallbackTask{std::move(res), EncodableValue(ocrResult)};
          if (!PostMessage(g_window_handle, kMsgOcrResult, reinterpret_cast<WPARAM>(task), 0)) {
            delete task;
          }
        }
      }).detach();

    } else if (call.method_name() == "getAvailableLanguages") {
      result->Success(EncodableValue(GetAvailableLanguagesNative()));
    } else {
      result->NotImplemented();
    }
  });
}

bool HandleWinOcrMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == kMsgOcrResult) {
    auto* task = reinterpret_cast<OcrCallbackTask*>(wparam);
    if (task) {
      if (task->result) {
        task->result->Success(task->value);
      }
      delete task;
    }
    return true;
  }
  return false;
}
