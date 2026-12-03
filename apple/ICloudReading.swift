import CloudKit
import CryptoKit
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

enum ICloudReading {
  // Flutter invokes this channel on its platform thread.
  private final class Requests { var active = [Int: Task<Void, Never>]() }

  static func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.modu.reader/icloud_reading", binaryMessenger: messenger)
    #if MODU_CLOUDKIT
    let transfers = Requests()
    #endif
    channel.setMethodCallHandler { call, result in
      #if MODU_CLOUDKIT
      let request = (call.arguments as? [String: Any])?["request"] as? Int
      if call.method == "cancel" {
        if let request { transfers.active[request]?.cancel() }
        result(nil)
        return
      }
      let task = Task {
        let value: Any?
        do { value = try await handle(call) }
        catch { value = failure(error) }
        await MainActor.run {
          if let request { transfers.active.removeValue(forKey: request) }
          result(value)
        }
      }
      if let request { transfers.active[request] = task }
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
    default: return try await library(call.method, args, db)
    }
  }

  private static let zone = CKRecordZone.ID(zoneName: "ModuLibrary", ownerName: CKCurrentUserDefaultName)
  private static let itemType = "ModuLibraryItem"
  private static let keys = ["filePath", "directory", "byteCount"]

  private static func recordID(_ path: String) -> CKRecord.ID {
    let digest = SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    return CKRecord.ID(recordName: digest, zoneID: zone)
  }

  private static func metadata(_ record: CKRecord) throws -> [String: Any] {
    guard record.recordType == itemType, let path = record["filePath"] as? String,
          recordID(path) == record.recordID, let dir = record["directory"] as? NSNumber,
          let size = record["byteCount"] as? NSNumber, size.int64Value >= 0,
          let tag = record.recordChangeTag, let date = record.modificationDate else { throw CKError(.internalError) }
    return ["id": record.recordID.recordName, "path": path, "dir": dir.boolValue,
            "size": size.int64Value, "tag": tag, "modified": Int64(date.timeIntervalSince1970 * 1000)]
  }

  private static func fetch(_ path: String, _ db: CKDatabase, assets: Bool = false) async throws -> CKRecord? {
    let id = recordID(path)
    do {
      let found = try await db.records(for: [id], desiredKeys: assets ? keys + ["parts"] : keys)
      guard let result = found[id] else { throw CKError(.internalError) }
      let record = try result.get()
      _ = try metadata(record)
      return record
    } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
      return nil
    }
  }

  private static func save(_ record: CKRecord, _ db: CKDatabase) async throws {
    try Task.checkCancellation()
    let results = try await db.modifyRecords(saving: [record], deleting: [],
                                             savePolicy: .ifServerRecordUnchanged, atomically: false)
    guard let saved = results.saveResults[record.recordID] else { throw CKError(.internalError) }
    _ = try saved.get()
  }

  private static func library(_ method: String, _ args: [String: Any], _ db: CKDatabase) async throws -> Any? {
    if method == "changes" {
      let bytes = (args["token"] as? FlutterStandardTypedData)?.data
      let token = try bytes.flatMap { try NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
      do {
        let page = try await db.recordZoneChanges(inZoneWith: zone, since: token, desiredKeys: keys, resultsLimit: 400)
        let rows = try page.modificationResultsByID.values.map { try metadata($0.get().record) }
        let next = try NSKeyedArchiver.archivedData(withRootObject: page.changeToken, requiringSecureCoding: true)
        return ["records": rows, "deleted": page.deletions.map { $0.recordID.recordName },
                "token": FlutterStandardTypedData(bytes: next), "more": page.moreComing]
      } catch let error as CKError where error.code == .zoneNotFound {
        if token != nil { throw CKError(.changeTokenExpired) }
        return ["records": [], "deleted": [], "more": false] as [String: Any]
      }
    }
    guard let path = args["path"] as? String,
          path == "modu" || path.hasPrefix("modu/"),
          !path.contains("\\"), !path.utf8.contains(0),
          !path.components(separatedBy: "/").contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else {
      throw CKError(.invalidArguments)
    }
    let existing = try await fetch(path, db, assets: method == "get")
    let isDir = (existing?["directory"] as? NSNumber)?.boolValue
    switch method {
    case "stat": return try existing.map(metadata)
    case "remove":
      guard let existing else { return nil }
      guard isDir == false else { throw CKError(.invalidArguments) }
      _ = try await db.deleteRecord(withID: existing.recordID)
      return nil
    case "mkdir":
      if isDir == true { return nil }
      if existing != nil { throw CKError(.invalidArguments) }
      if path == "modu" {
        _ = try await db.save(CKRecordZone(zoneID: zone))
      }
      let folder = CKRecord(recordType: itemType, recordID: recordID(path))
      folder["filePath"] = path
      folder["directory"] = NSNumber(value: 1)
      folder["byteCount"] = NSNumber(value: 0)
      do { try await save(folder, db) }
      catch let error as CKError where error.code == .serverRecordChanged {
        guard let winner = try await fetch(path, db), (winner["directory"] as? NSNumber)?.boolValue == true else { throw error }
      }
      return nil
    case "put", "get":
      guard let local = args["local"] as? String, local.hasPrefix("/"), isDir != true else { throw CKError(.invalidArguments) }
      let url = URL(fileURLWithPath: local)
      if method == "get" {
        guard let record = existing else { throw CKError(.unknownItem) }
        try unpack(record, to: url)
        return nil
      }
      if args["createOnly"] as? Bool == true && existing != nil { throw CKError(.serverRecordChanged) }
      if let tag = args["tag"] as? String, tag != existing?.recordChangeTag { throw CKError(.serverRecordChanged) }
      let record = existing ?? CKRecord(recordType: itemType, recordID: recordID(path))
      record["filePath"] = path
      record["directory"] = NSNumber(value: 0)
      let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
      defer { try? FileManager.default.removeItem(at: staging) }
      try pack(url, into: record, staging: staging)
      try await save(record, db)
      return nil
    default: return FlutterMethodNotImplemented
    }
  }

  static func pack(_ url: URL, into record: CKRecord, staging: URL) throws {
    let input = try FileHandle(forReadingFrom: url)
    defer { try? input.close() }
    var parts = [CKAsset]()
    var size: Int64 = 0
    while let bytes = try input.read(upToCount: 16 * 1024 * 1024), !bytes.isEmpty {
      try Task.checkCancellation()
      let part = staging.appendingPathComponent(String(parts.count))
      try bytes.write(to: part)
      parts.append(CKAsset(fileURL: part))
      size += Int64(bytes.count)
    }
    record["byteCount"] = NSNumber(value: size)
    record["parts"] = parts.isEmpty ? nil : parts as NSArray
  }

  static func unpack(_ record: CKRecord, to url: URL) throws {
    guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CKError(.assetFileNotFound) }
    let file = try FileHandle(forWritingTo: url)
    defer { try? file.close() }
    var size: Int64 = 0
    for asset in record["parts"] as? [CKAsset] ?? [] {
      guard let part = asset.fileURL else { throw CKError(.assetFileNotFound) }
      let input = try FileHandle(forReadingFrom: part)
      defer { try? input.close() }
      while let bytes = try input.read(upToCount: 1024 * 1024), !bytes.isEmpty {
        try Task.checkCancellation()
        try file.write(contentsOf: bytes)
        size += Int64(bytes.count)
      }
    }
    guard size == (record["byteCount"] as? NSNumber)?.int64Value else { throw CKError(.assetFileModified) }
    try file.synchronize()
  }

  private static func failure(_ error: Error) -> FlutterError {
    var reason = "io"
    if let ck = error as? CKError {
      if ck.code == .partialFailure, let cause = ck.partialErrorsByItemID?.values.first { return failure(cause) }
      switch ck.code {
      case .notAuthenticated, .permissionFailure: reason = "account"
      case .missingEntitlement, .badContainer: reason = "unavailable"
      case .serverRecordChanged: reason = "conflict"
      case .unknownItem: reason = "missing"
      case .changeTokenExpired: reason = "token"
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
