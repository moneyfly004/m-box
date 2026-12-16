import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mbox/core/models/models.dart';
import 'package:mbox/core/proxy/singbox_config.dart';
import 'package:mbox/core/services/subscription_service.dart';

/// 神灯 MagicLamp 这类节点必须带 sing-box multiplex(yamux)。
/// MBox 之前的订阅解析/配置生成会丢掉该字段，导致裸 Trojan 连接被服务端拒绝。
void main() {
  const jsonConfig = r'''
{
  "outbounds": [
    {"type":"selector","tag":"select","outbounds":["proxy-1"]},
    {
      "type":"trojan","tag":"proxy-1","server":"171.15.37.202","server_port":59443,
      "password":"pw-1","tls":{"enabled":true,"server_name":"","insecure":true},
      "multiplex":{"enabled":true,"protocol":"yamux","padding":true}
    },
    {
      "type":"trojan","tag":"proxy-2","server":"171.15.37.203","server_port":59443,
      "password":"pw-2","tls":{"enabled":true,"server_name":"","insecure":true}
    }
  ]
}
''';

  test('sing-box JSON 导入：trojan 字段 + multiplex 保留', () {
    expect(SubscriptionService.looksLikeSubscription(jsonConfig), isTrue);
    final nodes = SubscriptionService.parseClashYaml(jsonConfig);
    expect(nodes, hasLength(2));
    final trojan = nodes.firstWhere((n) => n.tag == 'proxy-1');
    expect(trojan.type, 'trojan');
    expect(trojan.server, '171.15.37.202');
    expect(trojan.port, 59443);
    expect(trojan.password, 'pw-1');
    expect(trojan.raw['smux'], isA<Map>());
    final built = SingBoxConfigBuilder.buildOutbounds(nodes);
    final ob = built.outbounds.firstWhere((o) => o['tag'] == 'proxy-1');
    expect(ob['multiplex'], {
      'enabled': true,
      'protocol': 'yamux',
      'padding': true,
    });
    final plain = built.outbounds.firstWhere((o) => o['tag'] == 'proxy-2');
    expect(plain.containsKey('multiplex'), isFalse);
    // 配置可被 sing-box 接受（本测试只做结构，真实内核校验由 CI/e2e 覆盖）。
    expect(jsonEncode(ob), contains('"protocol":"yamux"'));
  });

  test('Clash smux 字段：enable/protocol/padding 归一化', () {
    const yaml = '''
proxies:
  - name: mux-node
    type: trojan
    server: 171.15.37.202
    port: 59443
    password: pw
    sni: ""
    skip-cert-verify: true
    smux:
      enable: true
      protocol: yamux
      padding: true
''';
    final nodes = SubscriptionService.parseClashYaml(yaml);
    expect(nodes, hasLength(1));
    final built = SingBoxConfigBuilder.buildOutbounds(nodes);
    final ob = built.outbounds.firstWhere((o) => o['tag'] == 'mux-node');
    expect(ob['multiplex'], {
      'enabled': true,
      'protocol': 'yamux',
      'padding': true,
    });
  });

  test('multiplex 不写入非 TCP 出站（避免 sing-box 因字段不支持 FATAL）', () {
    const yaml = '''
proxies:
  - name: hy2
    type: hysteria2
    server: 1.2.3.4
    port: 443
    password: pw
    smux:
      enable: true
      protocol: yamux
      padding: true
''';
    final built = SingBoxConfigBuilder.buildOutbounds(
      SubscriptionService.parseClashYaml(yaml),
    );
    final ob = built.outbounds.firstWhere((o) => o['tag'] == 'hy2');
    expect(ob.containsKey('multiplex'), isFalse);
  });

  test('普通 Clash/JSON 故障页不被当作可解析节点', () {
    expect(
      SubscriptionService.looksLikeSubscription('{"outbounds": "oops"}'),
      isFalse,
    );
    expect(
      SubscriptionService.looksLikeSubscription('<html>oops</html>'),
      isFalse,
    );
    expect(SubscriptionService.parseClashYaml('{"outbounds":"oops"}'), isEmpty);
  });
}
