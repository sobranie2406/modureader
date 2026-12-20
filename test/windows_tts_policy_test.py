"""Compile/run the shared C++ fallback policy, without Windows/Flutter mocks.

This tests actual production policy helpers, not native SAPI playback.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

PROGRAM = r'''
#include "speech_policy.h"
#include <cassert>
#include <string>
int main(int argc, char** argv) {
  assert(argc == 2);
  using namespace modu_tts;
  const std::string mode = argv[1];
  if (mode == "retry") {
    for (bool sapi : {false, true})
      for (bool started : {false, true})
        for (bool speaking : {false, true})
          assert(CanRetryWithSapi(sapi, started, speaking) == (!sapi && !started && speaking));
  } else if (mode == "rate") {
    // Reader range 0.1x..4.0x, 1.0x neutral.
    assert(IsValidReaderRate(0.1));
    assert(IsValidReaderRate(1.0));
    assert(IsValidReaderRate(2.5));
    assert(IsValidReaderRate(4.0));
    assert(!IsValidReaderRate(0.0));
    assert(!IsValidReaderRate(4.1));
    assert(!IsValidReaderRate(-1.0));
    // SAPI logarithmic steps: 0 is normal, -10 about 1/3x, 10 about 3x.
    assert(SapiRate(1.0) == 0);
    assert(SapiRate(0.1) == -10);
    assert(SapiRate(0.5) == -6);
    assert(SapiRate(2.0) == 6);
    assert(SapiRate(2.5) == 8);
    assert(SapiRate(4.0) == 10);
    long previous = -100;
    for (int i = 10; i <= 400; i++) {
      const auto value = SapiRate(i / 100.0);
      assert(value >= previous && value >= -10 && value <= 10);
      previous = value;
    }
    // WinRT synthesis is linear across the reader range: Microsoft Yaoyao
    // measured 2.0x, 2.5x and 4.0x with proportionally shorter audio, so the
    // requested rate above 0.5x must reach the voice unchanged. Rates below
    // 0.5x are synthesized at 0.5x and slowed down by media playback.
    assert(WinrtSynthesisRate(0.5) == 0.5);
    assert(WinrtSynthesisRate(1.0) == 1.0);
    assert(WinrtSynthesisRate(2.0) == 2.0);
    assert(WinrtSynthesisRate(2.5) == 2.5);
    assert(WinrtSynthesisRate(4.0) == 4.0);
    assert(WinrtSynthesisRate(0.1) == 0.5);
    assert(WinrtPlaybackRate(0.5) == 1.0);
    assert(WinrtPlaybackRate(1.0) == 1.0);
    assert(WinrtPlaybackRate(2.0) == 1.0);
    assert(WinrtPlaybackRate(2.5) == 1.0);
    assert(WinrtPlaybackRate(4.0) == 1.0);
    assert(WinrtPlaybackRate(0.1) == 0.2);
    assert(WinrtPlaybackRate(0.4) == 0.8);
    for (int i = 1; i <= 40; i++) {
      const double r = i / 10.0;
      assert(IsValidReaderRate(r));
      const double synthesis = WinrtSynthesisRate(r);
      assert(synthesis >= 0.5 && synthesis <= 4.0);
      if (r >= 0.5) assert(synthesis == r);
      const double playback = WinrtPlaybackRate(r);
      assert(playback > 0.0);
      assert(playback <= 1.0);
      // Fast rates rely on synthesis alone; nothing below 0.5x is dropped.
      if (r >= 2.0) assert(synthesis > 2.0 || r == 2.0);
      assert(std::abs(synthesis * playback - r) < 1e-9);
    }
  } else if (mode == "pitch") {
    assert(SapiXml(L"正文", 0) == L"<pitch absmiddle=\"-10\">正文</pitch>");
    assert(SapiXml(L"正文", 1) == L"<pitch absmiddle=\"0\">正文</pitch>");
    assert(SapiXml(L"正文", 2) == L"<pitch absmiddle=\"10\">正文</pitch>");
  } else if (mode == "xml") {
    assert(SapiXml(L"<rate speed='10'>A&B</rate>", 1) ==
      L"<pitch absmiddle=\"0\">&lt;rate speed='10'&gt;A&amp;B&lt;/rate&gt;</pitch>");
  } else if (mode == "unicode") {
    assert(SapiXml(L"中文、English，😀\n下一行\t\r", 1) ==
      L"<pitch absmiddle=\"0\">中文、English，😀\n下一行\t\r</pitch>");
  } else if (mode == "controls") {
    assert(SapiXml(std::wstring_view(L"A\0B\x01 C", 7), 1) ==
      L"<pitch absmiddle=\"0\">AB C</pitch>");
  } else { return 2; }
}
'''


class WindowsTtsPolicyTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        compiler = shutil.which('clang++') or shutil.which('g++')
        if not compiler:
            raise unittest.SkipTest('C++ compiler unavailable')
        cls.temp = tempfile.TemporaryDirectory(prefix='modu-tts-policy-')
        cls.addClassCleanup(cls.temp.cleanup)
        source = Path(cls.temp.name) / 'policy_test.cpp'
        source.write_text(PROGRAM)
        cls.binary = Path(cls.temp.name) / 'policy_test'
        subprocess.run([compiler, '-std=c++17', '-Wall', '-Wextra', '-Werror',
                        '-I', str(ROOT / 'third_party/flutter_tts_windows'),
                        str(source), '-o', str(cls.binary)], check=True,
                       capture_output=True, text=True)

    def check_case(self, name):
        subprocess.run([str(self.binary), name], check=True, capture_output=True)

    def test_retry_gate(self): self.check_case('retry')
    def test_rate_range_and_neutral(self): self.check_case('rate')
    def test_pitch_range_and_neutral(self): self.check_case('pitch')
    def test_book_markup_is_not_executed(self): self.check_case('xml')
    def test_chinese_english_and_emoji_preserved(self): self.check_case('unicode')
    def test_illegal_xml_controls_filtered(self): self.check_case('controls')


if __name__ == '__main__':
    unittest.main()
