#include "flutter_window.h"

#include <optional>
#include <set>
#include "utils.h"
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include "native_crash_recorder.h"

#include "flutter/generated_plugin_registrant.h"

namespace {
int CALLBACK CollectFontFamily(const LOGFONTW* font, const TEXTMETRICW*,
                               DWORD, LPARAM data) {
  if (font->lfFaceName[0] != L'@') {
    reinterpret_cast<std::set<std::wstring>*>(data)->insert(font->lfFaceName);
  }
  return 1;
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  // Win32Window::Create first calls Destroy, even for a fresh instance.
  destroying_ = false;
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  flutter::MethodChannel<flutter::EncodableValue> fonts(
      flutter_controller_->engine()->messenger(), "com.modu.reader/desktop_fonts",
      &flutter::StandardMethodCodec::GetInstance());
  fonts.SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "listFamilies") {
      result->NotImplemented();
      return;
    }
    HDC dc = GetDC(nullptr);
    if (!dc) {
      result->Error("unavailable", "Could not enumerate fonts");
      return;
    }
    std::set<std::wstring> families;
    LOGFONTW query{};
    query.lfCharSet = DEFAULT_CHARSET;
    EnumFontFamiliesExW(dc, &query, CollectFontFamily,
                        reinterpret_cast<LPARAM>(&families), 0);
    ReleaseDC(nullptr, dc);
    flutter::EncodableList names;
    for (const auto& family : families) {
      names.emplace_back(Utf8FromUtf16(family.c_str()));
    }
    result->Success(flutter::EncodableValue(names));
  });
  AttachNativeCrashFilter();
  flutter::MethodChannel<flutter::EncodableValue> crash_channel(
      flutter_controller_->engine()->messenger(),
      "com.modu.reader/crash_diagnostics", &flutter::StandardMethodCodec::GetInstance());
  crash_channel.SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "read") { result->NotImplemented(); return; }
    result->Success(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("active"), flutter::EncodableValue(NativeCrashRecorderActive())},
        {flutter::EncodableValue("trace"), flutter::EncodableValue(ReadPreviousNativeCrash())}
    }));
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (destroying_) return;
  destroying_ = true;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (!destroying_ && flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      if (!destroying_ && flutter_controller_ && flutter_controller_->engine()) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
