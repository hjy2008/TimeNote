import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/local/app_database.dart';

/// 消息保障状态与系统开关操作。
///
/// 「消息保障」四件套 + 后台常驻：
/// 1. 通知使用权 —— 没有它收不到任何通知（可直接查状态）；
/// 2. 后台白名单（忽略电池优化）—— 防止后台被系统冻结，也让 Android 12+ 允许
///    后台重新拉起前台服务（可直接查状态 + 直接申请）；
/// 3. 自启动 —— 重启手机后自动恢复通知监听（厂商设置页，只能用户确认）；
/// 4. 关联启动 —— 允许系统/其他应用拉起时笺，降低被冻结概率（同上）；
/// 5. 后台常驻 —— App 自己的前台服务（常驻静音通知），2.14.0 起运行在独立进程
///    `:keepalive`：从最近任务划掉时笺也不会被连坐，常驻通知与通知监听继续工作；
///    进程被杀后靠心跳巡检 + 15 分钟闹钟 + JobScheduler 自愈。可直接开关（默认开）。
///
/// 自启动 / 关联启动 Android 没有查询接口（各厂商只在安全中心里给开关），
/// 所以本地记录「用户已确认」；后台白名单与通知使用权是实时查询的。
///
/// 另外：通知使用权「授权还在但系统没重绑」（App 更新后常见，表现为收不到通知）
/// 时，原生 [ListenerRepair] 状态机会自动逐级修复：先 requestRebind，失败再
/// 解绑重绑，仍失败就开关监听组件强制系统重绑；页面通过 [rebindListener] 手动
/// 触发同一套修复，不需要用户去系统设置把开关关掉再打开。
class MessageGuardController extends ChangeNotifier {
  MessageGuardController({
    MethodChannel? channel,
    Future<String?> Function(String key)? readSetting,
    Future<void> Function(String key, String value)? writeSetting,
  })  : _channel = channel ?? const MethodChannel(channelName),
        _readSetting = readSetting ?? AppDatabase.instance.getSetting,
        _writeSetting = writeSetting ?? AppDatabase.instance.setSetting;

  static const String channelName = 'tasks_flutter/message_guard';

  /// 自启动 / 关联启动的「用户已确认」持久化键
  static const String autoStartKey = 'guard_autostart_ok';
  static const String associateStartKey = 'guard_associate_ok';

  /// 全局单例：设置页摘要与消息保障页共用同一份状态
  static final MessageGuardController instance = MessageGuardController();

  static const int totalCount = 5;

  final MethodChannel _channel;
  final Future<String?> Function(String key) _readSetting;
  final Future<void> Function(String key, String value) _writeSetting;

  bool notificationAccess = false;
  bool batteryWhitelisted = false;
  bool autoStartConfirmed = false;
  bool associateStartConfirmed = false;

  /// 后台常驻（前台服务保活）是否开启
  bool keepAliveEnabled = false;

  /// 常驻服务当前是否真的在跑（关掉 / 被 ROM 清理 / 被拦截时为 false）。
  /// 常驻服务在独立进程 `:keepalive` 里，原生侧用心跳文件 + ActivityManager 判断。
  bool keepAliveRunning = false;

  /// 系统是否真的把通知监听服务连上了。
  ///
  /// App 更新后可能「授权还在，但系统没重绑」——这时通知一条都收不到，
  /// 原生侧会自动逐级修复（requestRebind → 解绑重绑 → 组件开关，见 ListenerRepair）。
  bool listenerConnected = false;

  /// 原生自动重连状态机的状态：
  /// - `connected`：已连接
  /// - `rebinding`：正在自动重连（会按失败时长逐级升级修复手段）
  /// - `needsUser`：自动重连长时间失败，需要用户去系统设置把「通知使用权」关掉再打开一次
  /// - `idle`：还没授权
  String listenerState = 'idle';

  /// 自动重连已尝试次数（诊断信息，页面展示 / 复制反馈用）
  int listenerHealAttempts = 0;

  /// 通知使用权是否真正生效：已授权 + 监听服务已连接
  bool get notificationReady => notificationAccess && listenerConnected;

  /// 小写厂商名（如 xiaomi / huawei），用于页面底部给对应设置路径提示
  String manufacturer = '';

  bool loading = true;

  /// 原生通道是否可用（测试 / 非 Android 环境下为 false，页面不报错）
  bool channelAvailable = true;

  int get readyCount => <bool>[
        notificationAccess,
        keepAliveEnabled,
        batteryWhitelisted,
        autoStartConfirmed,
        associateStartConfirmed,
      ].where((ready) => ready).length;

  bool get allReady => readyCount == totalCount;

  /// 重新查询原生状态 + 读取本地确认记录
  Future<void> load() async {
    loading = true;
    notifyListeners();
    await _loadNativeState();
    await _loadConfirmed();
    loading = false;
    notifyListeners();
  }

  Future<void> _loadNativeState() async {
    try {
      // 加超时：原生侧异常时不能让状态条一直卡在「正在刷新」
      final state = await _channel
          .invokeMapMethod<String, Object?>('getState')
          .timeout(const Duration(seconds: 3));
      if (state == null) {
        channelAvailable = false;
        return;
      }
      channelAvailable = true;
      notificationAccess = state['notificationAccess'] == true;
      listenerConnected = state['listenerConnected'] == true;
      listenerState = (state['listenerState'] as String?) ??
          (listenerConnected ? 'connected' : 'idle');
      listenerHealAttempts =
          (state['listenerHealAttempts'] as num?)?.toInt() ?? 0;
      batteryWhitelisted = state['batteryWhitelisted'] == true;
      keepAliveEnabled = state['keepAliveEnabled'] == true;
      keepAliveRunning = state['keepAliveRunning'] == true;
      manufacturer =
          (state['manufacturer'] as String? ?? '').trim().toLowerCase();
    } on MissingPluginException {
      channelAvailable = false;
    } catch (_) {
      // 查询失败保留旧值，下次刷新重试
    }
  }

  Future<void> _loadConfirmed() async {
    try {
      // 加超时：极端情况下（本地库尚未就绪 / 测试环境无平台通道）
      // 读取可能长时间不返回，不能让状态条一直卡在「正在刷新」。
      autoStartConfirmed = (await _readSetting(autoStartKey)
              .timeout(const Duration(seconds: 2))) ==
          '1';
      associateStartConfirmed = (await _readSetting(associateStartKey)
              .timeout(const Duration(seconds: 2))) ==
          '1';
    } catch (_) {
      // 本地设置读取失败 / 超时：保留旧值
    }
  }

  // ── 跳系统设置页 ──

  Future<bool> openNotificationAccess() =>
      _open('openNotificationAccessSettings');

  Future<bool> requestBatteryWhitelist() =>
      _open('requestBatteryWhitelist');

  /// 开 / 关「后台常驻」（原生前台服务保活）
  Future<bool> setKeepAliveEnabled(bool enabled) async {
    try {
      final result = await _channel.invokeMethod<bool>(
          'setKeepAliveEnabled', enabled);
      keepAliveEnabled = result ?? enabled;
      // 原生开关是异步生效的：重新查一次「服务是否在跑」
      keepAliveRunning = keepAliveEnabled && keepAliveRunning;
      notifyListeners();
      return keepAliveEnabled;
    } on MissingPluginException {
      channelAvailable = false;
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAutoStart() => _open('openAutoStartSettings');

  Future<bool> openAssociateStart() => _open('openAssociateStartSettings');

  Future<bool> openAppDetails() => _open('openAppDetailsSettings');

  /// 已授权但监听未连接时，触发原生完整修复。
  ///
  /// 原生 2.14.2 起不再只是 `requestRebind`，而是按失败时长逐级升级：
  /// requestRebind → 解绑重绑 → 开关监听组件，并会持续自动重试，直到连上为止。
  /// 返回是否真的发起了修复（未授权 / 已连接 会返回 false）。
  Future<bool> rebindListener() async {
    try {
      return await _channel.invokeMethod<bool>('rebindListener') ?? false;
    } on MissingPluginException {
      channelAvailable = false;
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 监听诊断文本（状态 / 失败次数 / 组件状态 / 最近事件），不含通知内容。
  /// 自动重连仍失败时，复制给开发者排查用。
  Future<String?> listenerDiagnostics() async {
    try {
      return await _channel.invokeMethod<String>('listenerDiagnostics');
    } on MissingPluginException {
      channelAvailable = false;
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _open(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? true;
    } on MissingPluginException {
      channelAvailable = false;
      return false;
    } catch (_) {
      return false;
    }
  }

  // ── 用户自报确认（自启动 / 关联启动）──

  Future<void> setAutoStartConfirmed(bool value) async {
    if (autoStartConfirmed == value) return;
    autoStartConfirmed = value;
    notifyListeners();
    await _writeConfirmed(autoStartKey, value);
  }

  Future<void> setAssociateStartConfirmed(bool value) async {
    if (associateStartConfirmed == value) return;
    associateStartConfirmed = value;
    notifyListeners();
    await _writeConfirmed(associateStartKey, value);
  }

  Future<void> _writeConfirmed(String key, bool value) async {
    try {
      await _writeSetting(key, value ? '1' : '0');
    } catch (_) {
      // 持久化失败只影响下次启动的默认值，不阻塞交互
    }
  }

  /// 厂商自启动页面的路径提示（页面底部展示）
  String get vendorHint {
    final m = manufacturer;
    if (m.contains('xiaomi') || m.contains('redmi') || m.contains('poco')) {
      return '小米 / Redmi：安全中心 → 应用管理 → 权限 → 自启动（关联启动同页）。';
    }
    if (m.contains('huawei') || m.contains('honor')) {
      return '华为 / 荣耀：设置 → 应用和服务 → 应用启动管理，把时笺改成手动管理并全部允许。';
    }
    if (m.contains('oppo') || m.contains('realme') || m.contains('oneplus')) {
      return 'OPPO / realme / 一加：设置 → 应用 → 时笺 → 自启动 / 关联启动。';
    }
    if (m.contains('vivo') || m.contains('iqoo')) {
      return 'vivo / iQOO：设置 → 应用与权限 → 权限管理 → 自启动 / 关联启动；'
          '再到 设置 → 电池 → 后台耗电管理 → 时笺，选「允许后台高耗电」。';
    }
    if (m.contains('meizu')) return '魅族：手机管家 → 权限管理 → 自启动。';
    if (m.contains('samsung')) {
      return '三星：设置 → 应用程序 → 时笺 → 电池 → 不受限制；自启动见「设备维护」。';
    }
    return '设置 → 应用 → 时笺 → 权限 / 电池，找到「自启动」「关联启动」「不受限制」开关。';
  }
}
