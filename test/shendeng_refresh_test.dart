import 'package:flutter_test/flutter_test.dart';
import 'package:mbox/core/models/models.dart';
import 'package:mbox/core/proxy/singbox_config.dart';
import 'package:mbox/core/services/shendeng_refresh_service.dart';

void main() {
  test('withEndpoint 更新 server/port/password 且保留 tag/type/raw', () {
    final n = ProxyNode(
      tag: 'Shendeng-香港-01',
      type: 'trojan',
      server: 'old.example.com',
      port: 59443,
      password: 'old-pass',
      tls: true,
      raw: const {'smux': {'enable': true, 'protocol': 'yamux'}},
    );
    final fresh = n.withEndpoint(
        server: 'new.example.com', port: 443, password: 'new-pass');
    expect(fresh.tag, n.tag);
    expect(fresh.type, 'trojan');
    expect(fresh.server, 'new.example.com');
    expect(fresh.port, 443);
    expect(fresh.password, 'new-pass');
    expect(fresh.raw['smux'], isA<Map>());
    expect(fresh.raw['server'], 'new.example.com');
    expect(fresh.raw['port'], 443);
    expect(fresh.raw['password'], 'new-pass');
    expect(fresh.raw['Server'], 'new.example.com');
    // isolate 会用 raw 重新构造 ProxyNode：必须能拿回新凭据。
    final roundTripped = ProxyNode.fromClashMap(fresh.raw);
    expect(roundTripped.server, 'new.example.com');
    expect(roundTripped.port, 443);
    expect(roundTripped.password, 'new-pass');
    expect(ShendengRefreshService.isShendeng(n), isTrue);
    expect(
      ShendengRefreshService.isShendeng(
          n.withEndpoint(server: 'x', port: 443, password: 'p')),
      isTrue,
    );
    final other = ProxyNode(
        tag: 'Other-HK', type: 'trojan', server: 'x', port: 443, password: 'p');
    expect(ShendengRefreshService.isShendeng(other), isFalse);
  });

  test('刷新后的凭据经 raw 重建后真正进入 sing-box 配置', () {
    final n = ProxyNode.fromClashMap({
      'name': 'Shendeng-香港-01',
      'type': 'trojan',
      'server': '122.114.33.47',
      'port': 59443,
      'password': 'old-pass',
      'tls': true,
      'sni': '122.114.33.47',
      'skip-cert-verify': true,
      'smux': {'enable': true, 'protocol': 'yamux', 'padding': true},
    });
    final fresh = n.withEndpoint(
        server: '171.15.37.207', port: 59443, password: 'new-pass');
    // 模拟连接时 compute(_buildConfigInIsolate) 重建节点的过程。
    final rebuilt = ProxyNode.fromClashMap(fresh.raw);
    final built = SingBoxConfigBuilder.buildOutbounds([rebuilt]);
    final out = built.outbounds.firstWhere((o) => o['tag'] == 'Shendeng-香港-01');
    expect(out['server'], '171.15.37.207');
    expect(out['server_port'], 59443);
    expect(out['password'], 'new-pass');
    // SNI 保持原线路值：实测成功配置即以旧 SNI 接入新入口，不能随 server 改动。
    expect((out['tls'] as Map)['server_name'], '122.114.33.47');
    expect(out['multiplex'], {
      'enabled': true,
      'protocol': 'yamux',
      'padding': true,
    });
  });
}
