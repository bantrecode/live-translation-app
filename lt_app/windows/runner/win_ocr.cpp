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

  // BẢO VỆ CHỐNG TỰ QUÉT ĐÈ LÊN GIAO DIỆN APP CHÍNH (Anti-Self-Scanning)
  // Nếu vùng chụp nằm đè lên cửa sổ chính của Live Translation, bỏ qua để tránh Feedback Loop lặp chữ
  if (g_window_handle != nullptr && IsWindow(g_window_handle) && IsWindowVisible(g_window_handle)) {
    RECT rcMain = {};
    if (GetWindowRect(g_window_handle, &rcMain)) {
      RECT rcCap = { x, y, x + width, y + height };
      RECT rcInter = {};
      if (IntersectRect(&rcInter, &rcMain, &rcCap)) {
        int interArea = (rcInter.right - rcInter.left) * (rcInter.bottom - rcInter.top);
        int capArea = width * height;
        if (capArea > 0 && interArea > capArea * 0.25) {
          response[EncodableValue("success")] = EncodableValue(false);
          response[EncodableValue("error")] = EncodableValue("Khung quét đang đè lên cửa sổ Live Translation. Vui lòng kéo khung sang cửa sổ Zoom, Teams hoặc tài liệu cần dịch.");
          return response;
        }
      }
    }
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

  // Chụp dữ liệu màn hình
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

// ============================================================================
// NATIVE TARGET FRAME WINDOW (KHUNG QUÉT OCR ĐỘC LẬP ĐA MÀN HÌNH)
// ============================================================================
HWND g_target_frame_hwnd = nullptr;
bool g_frame_class_registered = false;
bool g_target_frame_scanning = false; // Mặc định PAUSED để người dùng tự do kéo thả

LRESULT CALLBACK OcrTargetFrameWndProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
  switch (msg) {
    case WM_NCHITTEST: {
      POINT pt = { (short)LOWORD(lParam), (short)HIWORD(lParam) };
      RECT rc;
      GetWindowRect(hwnd, &rc);
      int const border = 8;
      int const titleH = 32;

      // Click nút đóng [ ✕ ] ở góc trên bên phải
      if (pt.x >= rc.right - 32 && pt.x <= rc.right && pt.y >= rc.top && pt.y <= rc.top + titleH) {
        return HTCLIENT;
      }

      // Click nút [ ▶ QUÉT / ⏸ TẠM DỪNG ] trên thanh tiêu đề
      if (pt.x >= rc.right - 145 && pt.x < rc.right - 36 && pt.y >= rc.top + 4 && pt.y <= rc.top + titleH - 4) {
        return HTCLIENT;
      }

      // 4 góc resize
      if (pt.y < rc.top + border && pt.x < rc.left + border) return HTTOPLEFT;
      if (pt.y < rc.top + border && pt.x > rc.right - border) return HTTOPRIGHT;
      if (pt.y > rc.bottom - border && pt.x < rc.left + border) return HTBOTTOMLEFT;
      if (pt.y > rc.bottom - border && pt.x > rc.right - border) return HTBOTTOMRIGHT;

      // 4 cạnh resize
      if (pt.y < rc.top + border) return HTTOP;
      if (pt.y > rc.bottom - border) return HTBOTTOM;
      if (pt.x < rc.left + border) return HTLEFT;
      if (pt.x > rc.right - border) return HTRIGHT;

      // Thanh tiêu đề trên cùng để kéo cửa sổ bay tự do giữa các màn hình
      if (pt.y < rc.top + titleH) return HTCAPTION;

      return HTCLIENT;
    }
    case WM_LBUTTONUP: {
      RECT rc;
      GetClientRect(hwnd, &rc);
      int x = (short)LOWORD(lParam);
      int y = (short)HIWORD(lParam);

      // Nút Đóng [ ✕ ]
      if (x >= rc.right - 32 && x <= rc.right && y >= 0 && y <= 32) {
        g_target_frame_scanning = false;
        ShowWindow(hwnd, SW_HIDE);
        return 0;
      }

      // Nút [ ▶ QUÉT / ⏸ TẠM DỪNG ]
      if (x >= rc.right - 145 && x < rc.right - 36 && y >= 4 && y <= 28) {
        g_target_frame_scanning = !g_target_frame_scanning;
        InvalidateRect(hwnd, NULL, TRUE);
        return 0;
      }
      break;
    }
    case WM_SIZE: {
      int w = LOWORD(lParam);
      int h = HIWORD(lParam);
      if (w > 0 && h > 0) {
        HRGN fullRgn = CreateRectRgn(0, 0, w, h);
        // Tạo lỗ thủng vật lý trong lòng khung (bỏ qua border 4px và titlebar 32px)
        int border = 4;
        int titleH = 32;
        if (w > border * 2 && h > titleH + border) {
          HRGN holeRgn = CreateRectRgn(border, titleH, w - border, h - border);
          HRGN finalRgn = CreateRectRgn(0, 0, 0, 0);
          CombineRgn(finalRgn, fullRgn, holeRgn, RGN_DIFF);
          SetWindowRgn(hwnd, finalRgn, TRUE);
          DeleteObject(fullRgn);
          DeleteObject(holeRgn);
        } else {
          SetWindowRgn(hwnd, fullRgn, TRUE);
        }
        InvalidateRect(hwnd, NULL, TRUE);
      }
      return 0;
    }
    case WM_PAINT: {
      PAINTSTRUCT ps;
      HDC hdc = BeginPaint(hwnd, &ps);
      RECT rc;
      GetClientRect(hwnd, &rc);

      // 1. Vẽ thanh tiêu đề trên đỉnh (Màu xanh đen sang trọng #0F172A)
      RECT titleRc = rc;
      titleRc.bottom = 32;
      HBRUSH hTitleBrush = CreateSolidBrush(RGB(15, 23, 42));
      FillRect(hdc, &titleRc, hTitleBrush);
      DeleteObject(hTitleBrush);

      // 2. Viền 4 cạnh khung: Màu Neon Cyan nếu đang quét, màu Vàng Hổ Phách nếu đang tạm dừng
      COLORREF borderColor = g_target_frame_scanning ? RGB(0, 229, 255) : RGB(245, 158, 11);
      HBRUSH hBorderBrush = CreateSolidBrush(borderColor);
      RECT bTop = { rc.left, 28, rc.right, 32 };
      RECT bLeft = { rc.left, 32, rc.left + 4, rc.bottom };
      RECT bRight = { rc.right - 4, 32, rc.right, rc.bottom };
      RECT bBottom = { rc.left, rc.bottom - 4, rc.right, rc.bottom };
      FillRect(hdc, &bTop, hBorderBrush);
      FillRect(hdc, &bLeft, hBorderBrush);
      FillRect(hdc, &bRight, hBorderBrush);
      FillRect(hdc, &bBottom, hBorderBrush);
      DeleteObject(hBorderBrush);

      SetBkMode(hdc, TRANSPARENT);
      HFONT hFont = CreateFontW(14, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
                               DEFAULT_CHARSET, OUT_OUTLINE_PRECIS,
                               CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY,
                               VARIABLE_PITCH, L"Segoe UI");
      HGDIOBJ oldFont = SelectObject(hdc, hFont);

      // 3. Tiêu đề hướng dẫn (Tiếng Việt rõ ràng, chuẩn Unicode)
      SetTextColor(hdc, borderColor);
      RECT textRc = titleRc;
      textRc.left += 10;
      textRc.right -= 150;
      const wchar_t* titleStr = g_target_frame_scanning
          ? L"VÙNG QUÉT OCR [ĐANG QUÉT...] - Kéo di chuyển / Chỉnh cỡ 4 góc"
          : L"VÙNG QUÉT OCR [TẠM DỪNG] - Kéo sang Zoom / Teams rồi bấm Quét";
      DrawTextW(hdc, titleStr, -1, &textRc, DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

      // 4. Nút bấm BẮT ĐẦU / TẠM DỪNG trên thanh tiêu đề
      RECT btnRc = { rc.right - 145, 4, rc.right - 36, 28 };
      COLORREF btnBg = g_target_frame_scanning ? RGB(225, 29, 72) : RGB(16, 185, 129);
      HBRUSH hBtnBrush = CreateSolidBrush(btnBg);
      FillRect(hdc, &btnRc, hBtnBrush);
      DeleteObject(hBtnBrush);

      SetTextColor(hdc, RGB(255, 255, 255));
      const wchar_t* btnLabel = g_target_frame_scanning ? L"⏸ DỪNG LẠI" : L"▶ BẮT ĐẦU";
      DrawTextW(hdc, btnLabel, -1, &btnRc, DT_CENTER | DT_VCENTER | DT_SINGLELINE);

      // 5. Nút đóng [ ✕ ]
      RECT closeRc = { rc.right - 32, 0, rc.right, 32 };
      SetTextColor(hdc, RGB(203, 213, 225));
      DrawTextW(hdc, L"✕", -1, &closeRc, DT_CENTER | DT_VCENTER | DT_SINGLELINE);

      SelectObject(hdc, oldFont);
      DeleteObject(hFont);
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_ERASEBKGND:
      return 1;
    case WM_CLOSE:
      g_target_frame_scanning = false;
      ShowWindow(hwnd, SW_HIDE);
      return 0;
  }
  return DefWindowProc(hwnd, msg, wParam, lParam);
}

void EnsureTargetFrameWindow(int initialX, int initialY, int initialW, int initialH) {
  if (g_target_frame_hwnd != nullptr && IsWindow(g_target_frame_hwnd)) {
    return;
  }

  HINSTANCE hInstance = GetModuleHandle(nullptr);
  if (!g_frame_class_registered) {
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(WNDCLASSEXW);
    wc.lpfnWndProc = OcrTargetFrameWndProc;
    wc.hInstance = hInstance;
    wc.lpszClassName = L"LiveTranslationOcrFrame";
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    RegisterClassExW(&wc);
    g_frame_class_registered = true;
  }

  g_target_frame_hwnd = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW,
      L"LiveTranslationOcrFrame",
      L"Live Translation - Target Frame",
      WS_POPUP | WS_VISIBLE,
      initialX, initialY, initialW, initialH,
      nullptr, nullptr, hInstance, nullptr);
}

}  // namespace

void RegisterWinOcr(flutter::BinaryMessenger* messenger, HWND window_handle) {
  g_window_handle = window_handle;

  static auto channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "lt/win_ocr", &flutter::StandardMethodCodec::GetInstance());

  channel->SetMethodCallHandler([](const MethodCall<EncodableValue>& call,
                                   std::unique_ptr<MethodResult<EncodableValue>> result) {
    if (call.method_name() == "captureAndOcr") {
      const auto* args = std::get_if<EncodableMap>(call.arguments());
      if (!args) {
        result->Error("INVALID_ARGUMENTS", "Arguments must be a map");
        return;
      }

      int x = 0;
      int y = 0;
      int width = 0;
      int height = 0;
      std::string language = "";

      auto it_x = args->find(EncodableValue("x"));
      if (it_x != args->end()) x = std::get<int>(it_x->second);

      auto it_y = args->find(EncodableValue("y"));
      if (it_y != args->end()) y = std::get<int>(it_y->second);

      auto it_w = args->find(EncodableValue("width"));
      if (it_w != args->end()) width = std::get<int>(it_w->second);

      auto it_h = args->find(EncodableValue("height"));
      if (it_h != args->end()) height = std::get<int>(it_h->second);

      auto it_l = args->find(EncodableValue("language"));
      if (it_l != args->end()) language = std::get<std::string>(it_l->second);

      auto res = std::move(result);
      std::thread([x, y, width, height, language, res = std::move(res)]() mutable {
        auto ocrResult = PerformScreenCaptureAndOcr(x, y, width, height, language);

        if (g_window_handle != nullptr) {
          auto* task = new OcrCallbackTask{std::move(res), EncodableValue(ocrResult)};
          if (!PostMessage(g_window_handle, kMsgOcrResult, reinterpret_cast<WPARAM>(task), 0)) {
            delete task;
          }
        }
      }).detach();

    } else if (call.method_name() == "getAvailableLanguages") {
      result->Success(EncodableValue(GetAvailableLanguagesNative()));
    } else if (call.method_name() == "showTargetFrame") {
      // Đặt vị trí mặc định ở góc phải màn hình để không che cửa sổ chính
      RECT rcMain = {};
      int initX = 300;
      int initY = 150;
      if (g_window_handle != nullptr && GetWindowRect(g_window_handle, &rcMain)) {
        initX = rcMain.right + 20;
        initY = rcMain.top;
      }
      EnsureTargetFrameWindow(initX, initY, 520, 340);
      g_target_frame_scanning = false; // Mặc định TẠM DỪNG khi vừa mở
      ShowWindow(g_target_frame_hwnd, SW_SHOW);
      SetWindowPos(g_target_frame_hwnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
      InvalidateRect(g_target_frame_hwnd, NULL, TRUE);
      result->Success(EncodableValue(true));
    } else if (call.method_name() == "hideTargetFrame") {
      g_target_frame_scanning = false;
      if (g_target_frame_hwnd != nullptr && IsWindow(g_target_frame_hwnd)) {
        ShowWindow(g_target_frame_hwnd, SW_HIDE);
      }
      result->Success(EncodableValue(true));
    } else if (call.method_name() == "isTargetFrameVisible") {
      bool vis = (g_target_frame_hwnd != nullptr && IsWindow(g_target_frame_hwnd) && IsWindowVisible(g_target_frame_hwnd));
      result->Success(EncodableValue(vis));
    } else if (call.method_name() == "getTargetFrameRect") {
      if (g_target_frame_hwnd != nullptr && IsWindow(g_target_frame_hwnd) && IsWindowVisible(g_target_frame_hwnd)) {
        RECT rc;
        GetWindowRect(g_target_frame_hwnd, &rc);
        EncodableMap map;
        map[EncodableValue("x")] = EncodableValue(static_cast<int>(rc.left + 4));
        map[EncodableValue("y")] = EncodableValue(static_cast<int>(rc.top + 32));
        map[EncodableValue("width")] = EncodableValue(static_cast<int>((rc.right - rc.left) - 8));
        map[EncodableValue("height")] = EncodableValue(static_cast<int>((rc.bottom - rc.top) - 36));
        result->Success(EncodableValue(map));
      } else {
        result->Success(EncodableValue(EncodableMap{}));
      }
    } else if (call.method_name() == "isTargetFrameScanning") {
      result->Success(EncodableValue(g_target_frame_scanning));
    } else if (call.method_name() == "setTargetFrameScanning") {
      const auto* val = std::get_if<bool>(call.arguments());
      if (val != nullptr) {
        g_target_frame_scanning = *val;
        if (g_target_frame_hwnd != nullptr && IsWindow(g_target_frame_hwnd)) {
          InvalidateRect(g_target_frame_hwnd, NULL, TRUE);
        }
      }
      result->Success(EncodableValue(true));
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
