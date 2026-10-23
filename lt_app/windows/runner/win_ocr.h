#ifndef RUNNER_WIN_OCR_H_
#define RUNNER_WIN_OCR_H_

#include <windows.h>
#include <flutter/binary_messenger.h>

// Registers the "lt/win_ocr" channel: captureAndOcr, getAvailableLanguages.
void RegisterWinOcr(flutter::BinaryMessenger* messenger, HWND window_handle);

// Handles custom Win32 messages dispatched to window_handle for async OCR completions.
bool HandleWinOcrMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

#endif  // RUNNER_WIN_OCR_H_

