import 'package:shared_preferences/shared_preferences.dart';

import 'moonplus_paths.dart';

/// 月读兼容模块里的身份标识约定。
///
/// 三处地方要用到同一套约定，集中在这里免得各写各的：
///
/// - **月读导入的时长记录**：用 [importedTimePrefix] 前缀标记。默读写回
///   月读统计时按这个前缀排除，避免「从 Kindle 导入的时长又被写回云端」
///   导致 Kindle 那边把同一段时长算两遍。
/// - **默读自己的设备身份**：用 [localDevicePrefix] 前缀标记。导入时按这个
///   前缀跳过云端里默读自己写上去的行，杜绝「自己写自己导」的循环。
abstract final class MoonplusIdentity {
  /// 月读导入的时长记录在 `modu_sync_records.sync_id` 上的前缀。
  static const importedTimePrefix = 'moonplus:';

  /// 默读在月读统计里用的设备标识前缀。
  static const localDevicePrefix = 'modu-';

  /// 本机设备标识在本地设置里的键。
  static const deviceIdKey = 'moonplusDeviceId';

  /// 写回月读统计时排除「月读导入行」的 SQL 条件。
  ///
  /// 写回 SQL 与 [isImportedTime] 必须用同一套判定，所以条件放在这里，
  /// 免得 SQL 里写死前缀、代码里另写一份，两边漂移。
  static const importedTimeSqlExclude =
      "COALESCE(r.sync_id, '') NOT LIKE '$importedTimePrefix%'";

  /// 这条同步记录是不是「从月读导入的时长」。
  static bool isImportedTime(String? syncId) =>
      syncId != null && syncId.startsWith(importedTimePrefix);

  /// 这个设备标识是不是默读自己生成的。
  static bool isLocalDevice(String? deviceId) =>
      deviceId != null && deviceId.startsWith(localDevicePrefix);

  /// 这条本地时长记录要不要写回月读云端。
  ///
  /// 月读导入的行不能再写回去：Kindle 拉取时会把它们当成「别的设备的
  /// 阅读」再入库一次，同一段时长就算两遍。
  static bool shouldWriteBack(String? syncId) => !isImportedTime(syncId);

  /// 云端这个设备分区目录是不是本机自己的。
  ///
  /// 月读按 `md5(device_id)` 给每台设备分目录，所以本机分区可以用
  /// 目录名直接认出来，导入时整个目录跳过，不必逐行过滤。
  static bool isOwnDeviceDir(String dirName, String deviceId) =>
      dirName == MoonplusPaths.digest(deviceId);

  /// 本机在月读统计里的稳定身份。
  ///
  /// 月读按 `md5(device_id)` 分目录存放每台设备的统计，所以这个值一旦
  /// 生成就不能再变：变了等于换了一个分区，Kindle 那边会把两段历史当成
  /// 两台设备的记录。沿用 KOSync 的写法：时间戳的 base36 加前缀。
  static Future<String> deviceIdOf() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(deviceIdKey) ?? '';
    if (existing.isNotEmpty) return existing;
    final created =
        '$localDevicePrefix${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    await prefs.setString(deviceIdKey, created);
    return created;
  }
}
