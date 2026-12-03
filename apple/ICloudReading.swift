import CloudKit
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

enum ICloudReading {
  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.modu.reader/icloud_reading", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      #if MODU_CLOUDKIT
      Task {
        let value: Any?
        do { value = try await handle(call) }
        catch { value = failure(error) }
        await MainActor.run { result(value) }
      }
      #else
      result(FlutterError(code: "icloud_unavailable", message: nil, details: nil))
      #endif
    }
  }

  #if MODU_CLOUDKIT
  private static func handle(_ call: FlutterMethodCall) async throws -> Any? {
    let container = CKContainer(identifier: "iCloud.com.modu.reader")
    let account = try await container.userRecordID().recordName
    if call.method == "account" { return account }
    guard let args = call.arguments as? [String: Any], args["account"] as? String == account else {
      throw CKError(.notAuthenticated)
    }
    let db = container.privateCloudDatabase
    switch call.method {
    case "read":
      guard let names = args["ids"] as? [String], names.count <= 50 else { throw CKError(.invalidArguments) }
      let ids = names.map { CKRecord.ID(recordName: $0) }
      let records = try await db.records(for: ids, desiredKeys: ["history"])
      var found = [String: Any]()
      for id in ids {
        guard let fetched = records[id] else { throw CKError(.internalError) }
        do {
          let record = try fetched.get()
          guard record.recordType == "ModuReadingHistory", let tag = record.recordChangeTag,
                let url = (record["history"] as? CKAsset)?.fileURL else { throw CKError(.assetFileNotFound) }
          found[id.recordName] = ["tag": tag, "payload": FlutterStandardTypedData(bytes: try Data(contentsOf: url))]
        } catch let error as CKError where error.code == .unknownItem { continue }
      }
      return found
    case "write":
      guard let name = args["id"] as? String, let bytes = args["payload"] as? FlutterStandardTypedData
      else { throw CKError(.invalidArguments) }
      let id = CKRecord.ID(recordName: name)
      let record: CKRecord
      if let tag = args["tag"] as? String {
        let fetched = try await db.records(for: [id], desiredKeys: [])
        guard let existing = try fetched[id]?.get(), existing.recordType == "ModuReadingHistory",
              existing.recordChangeTag == tag else { throw CKError(.serverRecordChanged) }
        record = existing
      } else {
        record = CKRecord(recordType: "ModuReadingHistory", recordID: id)
      }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try bytes.data.write(to: url, options: .atomic)
      defer { try? FileManager.default.removeItem(at: url) }
      record["history"] = CKAsset(fileURL: url)
      let saved = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false)
      guard let outcome = saved.saveResults[id] else { throw CKError(.internalError) }
      _ = try outcome.get()
      return nil
    default: return FlutterMethodNotImplemented
    }
  }

  private static func failure(_ error: Error) -> FlutterError {
    var reason = "io"
    if let ck = error as? CKError {
      if ck.code == .partialFailure, let cause = ck.partialErrorsByItemID?.values.first { return failure(cause) }
      switch ck.code {
      case .notAuthenticated, .permissionFailure: reason = "account"
      case .missingEntitlement, .badContainer: reason = "unavailable"
      case .serverRecordChanged, .unknownItem: reason = "conflict"
      case .quotaExceeded: reason = "quota"
      case .networkFailure, .networkUnavailable, .serviceUnavailable, .zoneBusy, .requestRateLimited:
        reason = "temporary"
      default: reason = "error_" + String(ck.errorCode)
      }
    }
    return FlutterError(code: "icloud_" + reason, message: nil, details: nil)
  }
  #endif
}
