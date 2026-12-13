import Cocoa
import CoreImage
import FlutterMacOS
import NaturalLanguage

class MainFlutterWindow: NSWindow {
  private var configTransferChannel: FlutterMethodChannel?
  private var brightnessChannel: FlutterMethodChannel?
  private var wordSelectionChannel: FlutterMethodChannel?
  private var brightness: WindowBrightness?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = BrightnessContentViewController(
      contentController: flutterViewController
    )
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    ICloudReading.register(flutterViewController.engine.binaryMessenger)
    ExternalBookFiles.shared.register(flutterViewController.engine.binaryMessenger)
    LinkedBookFiles.shared.register(flutterViewController.engine.binaryMessenger)
    registerConfigTransferChannel(flutterViewController)
    registerBrightnessChannel(flutterViewController)
    registerWordSelectionChannel(flutterViewController)
    let icons = FlutterMethodChannel(name: "com.modu.reader/app_icon",
                                     binaryMessenger: flutterViewController.engine.binaryMessenger)
    icons.setMethodCallHandler { call, result in
      guard call.method == "set" else { result(FlutterMethodNotImplemented); return }
      guard let id = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      if id == "modu" {
        NSApp.applicationIconImage = nil
      } else if let image = NSImage(named: "Modu" + id.capitalized) {
        NSApp.applicationIconImage = image
      } else {
        result(FlutterError(code: "app_icon", message: "Invalid Dock icon", details: nil))
        return
      }
      result(nil)
    }
    let fonts = FlutterMethodChannel(name: "com.modu.reader/desktop_fonts",
                                     binaryMessenger: flutterViewController.engine.binaryMessenger)
    fonts.setMethodCallHandler { call, result in
      guard call.method == "listFamilies" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") })
    }

    super.awakeFromNib()
  }

  private func registerWordSelectionChannel(_ controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "com.modu.reader/word_selection",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "bounds" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let args = call.arguments as? [String: Any],
            let text = args["text"] as? String,
            let offset = args["offset"] as? Int else {
        result(nil)
        return
      }
      result(ReflowWordSelection.bounds(text: text, offset: offset))
    }
    wordSelectionChannel = channel
  }

  private func registerBrightnessChannel(_ controller: FlutterViewController) {
    brightness = WindowBrightness(window: self)
    let channel = FlutterMethodChannel(
      name: "com.modu.reader/brightness",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setBrightness" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let self, let brightness = self.brightness else {
        result(FlutterError(code: "UNAVAILABLE", message: "Window is unavailable", details: nil))
        return
      }
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(code: "INVALID_ARGUMENT", message: "Missing brightness", details: nil))
        return
      }
      let raw = args["brightness"]
      let value = raw as? Double
      if raw != nil && !(raw is NSNull) && (value == nil || !value!.isFinite) {
        result(FlutterError(code: "INVALID_ARGUMENT", message: "Invalid brightness", details: nil))
        return
      }
      brightness.setBrightness(value)
      result(nil)
    }
    brightnessChannel = channel
  }

  private func registerConfigTransferChannel(_ controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "com.modu.reader/config_transfer",
      binaryMessenger: controller.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterError(code: "UNAVAILABLE", message: "Window is unavailable", details: nil))
        return
      }
      switch call.method {
      case "generateQrCode":
        guard
          let arguments = call.arguments as? [String: Any],
          let text = arguments["text"] as? String,
          !text.isEmpty
        else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "QR text is empty", details: nil))
          return
        }
        guard let data = self.generateQrCode(text) else {
          result(FlutterError(
            code: "QR_TOO_LARGE",
            message: "配置内容过长，无法生成单个二维码，请使用配置代码导入。",
            details: nil
          ))
          return
        }
        result(FlutterStandardTypedData(bytes: data))
      case "decodeQrCode":
        guard
          let arguments = call.arguments as? [String: Any],
          let path = arguments["path"] as? String,
          !path.isEmpty
        else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "Image path is empty", details: nil))
          return
        }
        guard let value = self.decodeQrCode(path) else {
          result(FlutterError(
            code: "QR_NOT_FOUND",
            message: "图片中没有识别到有效二维码。",
            details: nil
          ))
          return
        }
        result(value)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    configTransferChannel = channel
  }

  private func generateQrCode(_ text: String) -> Data? {
    guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
    filter.setValue(Data(text.utf8), forKey: "inputMessage")
    filter.setValue("L", forKey: "inputCorrectionLevel")
    guard let output = filter.outputImage else { return nil }

    let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
    let context = CIContext(options: [.useSoftwareRenderer: false])
    guard let image = context.createCGImage(scaled, from: scaled.extent.integral) else {
      return nil
    }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  }

  private func decodeQrCode(_ path: String) -> String? {
    guard let image = CIImage(contentsOf: URL(fileURLWithPath: path)) else {
      return nil
    }
    let context = CIContext(options: [.useSoftwareRenderer: false])
    guard let detector = CIDetector(
      ofType: CIDetectorTypeQRCode,
      context: context,
      options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
    ) else {
      return nil
    }
    return detector.features(in: image)
      .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
      .first
  }
}

/// System word segmentation, including Chinese, without a downloaded dictionary.
/// Flutter's positions are UTF-16 offsets, not Swift Character indices.
enum ReflowWordSelection {
  static func bounds(text: String, offset: Int) -> [Int]? {
    let length = text.utf16.count
    guard length > 0, length <= 65536, offset >= 0, offset <= length else { return nil }
    let index = min(offset, length - 1)
    // Normalize an offset inside a surrogate pair/grapheme to its start.
    let character = (text as NSString).rangeOfComposedCharacterSequence(at: index)
    guard let position = Range(character, in: text)?.lowerBound else { return nil }
    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.string = text
    let range = tokenizer.tokenRange(at: position)
    let native = NSRange(range, in: text)
    guard native.length > 0, native.location <= index,
          index < NSMaxRange(native),
          text[range].unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else {
      return nil
    }
    return [native.location, NSMaxRange(native)]
  }
}
