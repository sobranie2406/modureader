#pragma once
#include <cmath>
#include <string>
#include <string_view>

namespace modu_tts {
// The reader exposes 0.1x..4.0x with 1.0x as the neutral speaking rate.
constexpr double kMinReaderRate = 0.1;
constexpr double kMaxReaderRate = 4.0;
// Windows speech engines cannot reach the whole reader range directly.
// WinRT SpeakingRate scales linearly with the requested rate: Microsoft
// Yaoyao rendered 0.1x..6.0x with proportional audio length when measured
// locally, so 0.5x..4.0x is synthesized directly (no playback trick needed).
// The documented floor is 0.5x: slower requests are synthesized at 0.5x and
// slowed down by the MediaPlayer playback rate (0.2x..0.8x).
constexpr double kMinWinrtSynthesisRate = 0.5;

inline bool CanRetryWithSapi(bool using_sapi, bool audio_started, bool speaking) {
  return !using_sapi && !audio_started && speaking;
}
inline bool IsValidReaderRate(double rate) {
  return std::isfinite(rate) && rate >= kMinReaderRate && rate <= kMaxReaderRate;
}
// 1.0x maps to the engine's normal rate and the whole reader range above
// 0.5x is spoken directly by the voice. Requests below 0.5x use 0.5x
// synthesis and WinrtPlaybackRate below makes up the rest.
inline double WinrtSynthesisRate(double rate) {
  if (!std::isfinite(rate)) return 1.0;
  if (rate < kMinWinrtSynthesisRate) return kMinWinrtSynthesisRate;
  if (rate > kMaxReaderRate) return kMaxReaderRate;
  return rate;
}
// Only sub-0.5x requests need media playback compensation (0.1x -> 0.2,
// 0.4x -> 0.8). Everything from 0.5x to 4.0x plays at 1.0.
inline double WinrtPlaybackRate(double rate) {
  if (!std::isfinite(rate) || rate <= 0) return 1.0;
  return rate / WinrtSynthesisRate(rate);
}
// SAPI rate steps are logarithmic: 0 is normal, -10 is about 1/3x, 10 is 3x.
inline long SapiRate(double rate) {
  if (!std::isfinite(rate) || rate <= 0) return 0;
  const double steps = 10.0 * std::log10(rate) / std::log10(3.0);
  const long rounded = static_cast<long>(std::lround(steps));
  if (rounded < -10) return -10;
  if (rounded > 10) return 10;
  return rounded;
}
inline std::wstring SapiXml(std::wstring_view text, double pitch) {
  std::wstring escaped;
  for (const auto ch : text) {
    if (ch == L'&') escaped += L"&amp;";
    else if (ch == L'<') escaped += L"&lt;";
    else if (ch == L'>') escaped += L"&gt;";
    // XML 1.0 forbids most control characters; ignore them instead of causing
    // a whole book paragraph to fail synthesis.
    else if (ch >= 0x20 || ch == L'\t' || ch == L'\n' || ch == L'\r') escaped += ch;
  }
  const auto amount = static_cast<int>(std::lround((pitch - 1.0) * 10));
  return L"<pitch absmiddle=\"" + std::to_wstring(amount) + L"\">" + escaped + L"</pitch>";
}
}  // namespace modu_tts
