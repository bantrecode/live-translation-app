#ifndef RUNNER_WIN_AUDIO_H_
#define RUNNER_WIN_AUDIO_H_

#include <flutter/binary_messenger.h>

// Registers the "lt/winaudio" channel: start / stop / read (PCM16 mono 16 kHz of system output).
void RegisterWinAudio(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_WIN_AUDIO_H_
