import 'package:flutter_test/flutter_test.dart';
import 'package:mbox/core/models/models.dart';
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
    expect(fresh.raw['Server'], 'new.example.com');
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
}
