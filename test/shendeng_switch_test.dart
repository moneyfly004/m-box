// 神灯短 TTL 线路的切换语义回归：
// 凭据在建连时写进内核配置，仅靠 Clash API selector 热切不会更新 password。
// 已连接时应断开重连，让 connect() 重新申请该线路并重建配置。
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mbox/core/models/models.dart';
import 'package:mbox/core/proxy/proxy_core.dart';
import 'package:mbox/core/proxy/proxy_core_cli.dart';
import 'package:mbox/core/services/account_service.dart';
import 'package:mbox/core/services/settings_store.dart';
import 'package:mbox/core/services/update_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeKernel implements ProxyCore {
  final List<Map<String, dynamic>> startCalls = [];
  int stopCalls = 0;
  bool running = false;

  @override
  Future<void> start(Map<String, dynamic> config) async {
    startCalls.add(config);
    running = false;
    throw StateError('fake kernel: 测试环境不启动真实内核');
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    running = false;
  }

  @override
  Future<void> switchMode(bool smart) async {}

  @override
  Future<void> switchNode(String tag) async {}

  @override
  Future<int> testNodeDelay(String tag,
          {Duration timeout = const Duration(seconds: 5), String? url}) async =>
      -1;

  @override
  Future<void> setKernelLogLevel(String level) async {}

  @override
  bool get isRunning => running;

  @override
  String? get lastError => 'fake kernel';

  @override
  VoidCallback? onUnexpectedExit;

  @override
  void Function(double upMbps, double downMbps)? onTraffic;

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final conn = ConnectionController.instance;
  late _FakeKernel kernel;

  final shendeng = ProxyNode(
    tag: 'Shendeng-香港-01',
    type: 'trojan',
    server: '122.114.33.47',
    port: 59443,
    password: 'stale-pass',
    tls: true,
    raw: const {
      'name': 'Shendeng-香港-01',
      'type': 'trojan',
      'server': '122.114.33.47',
      'port': 59443,
      'password': 'stale-pass',
      'tls': true,
      'sni': '122.114.33.47',
      'smux': {'enable': true, 'protocol': 'yamux', 'padding': true},
    },
  );
  final ordinary = ProxyNode(
    tag: '普通-HK',
    type: 'ss',
    server: '1.2.3.4',
    port: 8388,
    raw: const {},
  );

  setUp(() {
    ProxyCoreCli.manageSystemProxy = false;
    kernel = _FakeKernel();
    conn.debugSetCore(kernel);
    conn.autoReconnect = false;
    conn.autoTest = false;
    AccountService.instance.reset();
    UpdateInfo.currentVersion = '9.9.9';
    SharedPreferences.setMockInitialValues({
      'mbox_settings_v1': '{"autoReconnect":false,"autoTest":false}',
    });
    SettingsStore.resetForTest();
    conn.nodes = [ordinary, shendeng];
    conn.current = ordinary;
    conn.status = ConnStatus.connected;
    kernel.running = true; // 模拟已连接（内核已启动）
  });

  tearDown(() async {
    try {
      if (conn.status != ConnStatus.disconnected) await conn.disconnect();
    } catch (_) {}
    conn.pinnedTag = null;
    conn.lockedCountry = null;
    ProxyCoreCli.manageSystemProxy = true;
    conn.debugSetCore(ProxyCoreFactory.create());
    AccountService.instance.reset();
    SettingsStore.resetForTest();
  });

  test('已连接切到神灯节点会断开重连并重新生成内核配置', () async {
    await conn.switchNode(shendeng, userInitiated: true);

    expect(kernel.stopCalls, 1, reason: '旧内核必须先停掉，不能只热切 selector');
    expect(kernel.startCalls.length, 1,
        reason: '必须重新 start 内核以带上刷新后的凭据');
    final cfg = kernel.startCalls.last;
    final outbounds = (cfg['outbounds'] as List).cast<Map<String, dynamic>>();
    final select = outbounds.firstWhere((o) => o['tag'] == 'select');
    expect(select['default'], 'Shendeng-香港-01');
    expect(outbounds.any((o) => o['tag'] == 'Shendeng-香港-01'), isTrue);
    expect(conn.pinnedTag, 'Shendeng-香港-01');
    expect(conn.current?.tag, 'Shendeng-香港-01');
  });

  test('未连接切神灯节点只改选择，不预刷新、不启动内核', () async {
    conn.status = ConnStatus.disconnected;
    kernel.running = false; // isRunning == false
    await conn.switchNode(shendeng, userInitiated: true);

    expect(kernel.stopCalls, 0);
    expect(kernel.startCalls, isEmpty);
    expect(conn.current?.tag, 'Shendeng-香港-01');
    expect(conn.pinnedTag, 'Shendeng-香港-01');
  });
}
