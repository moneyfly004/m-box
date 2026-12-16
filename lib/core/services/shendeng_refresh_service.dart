import 'dart:convert';

import 'package:dio/dio.dart';

import '../models/models.dart';
import 'app_log.dart';
import 'subscription_cache.dart';

/// 神灯（MagicLamp）短 TTL 节点连接前刷新。
///
/// 神灯 App 的机制是：每次连接当前线路时调用 `/user/link/start` 新申请一份
/// <90 秒有效期的节点凭据；同一线路的新请求会让旧凭据失效。订阅站提供
/// `/shendeng-refresh` 网关代理这个调用，MBox 在建立隧道前刷新当前节点。
class ShendengRefreshService {
  ShendengRefreshService._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 5),
      responseType: ResponseType.plain,
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  static bool isShendeng(ProxyNode node) =>
      node.tag.startsWith('Shendeng-') && node.type == 'trojan';

  /// 返回带新 server/port/password 的节点；非神灯节点、网关不可用或响应
  /// 非法时原样返回，绝不因为刷新失败而阻断其他线路。
  static Future<ProxyNode> refresh(ProxyNode node) async {
    if (!isShendeng(node)) return node;
    try {
      final cached = await SubscriptionCache.instance.readLatest();
      if (cached == null) return node;
      final uri = Uri.tryParse(cached.subscribeUrl);
      if (uri == null) return node;
      final token = uri.queryParameters['token'] ?? '';
      if (token.isEmpty) return node;
      final endpoint = uri.replace(
        path: '/shendeng-refresh',
        queryParameters: {'token': token, 'node': node.tag},
      );
      final resp = await _dio.getUri<String>(
        endpoint,
        options: Options(
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'MBox/1.0.4',
          },
        ),
      );
      if (resp.statusCode != 200) return node;
      final data = jsonDecode(resp.data ?? '');
      if (data is! Map || data['ok'] != true) return node;
      final n = data['node'];
      if (n is! Map) return node;
      final server = n['server']?.toString() ?? '';
      final rawPort = n['port'];
      final port = rawPort is num
          ? rawPort.toInt()
          : int.tryParse(rawPort?.toString() ?? '') ?? 0;
      final password = n['password']?.toString() ?? '';
      if (server.isEmpty || port <= 0 || password.isEmpty) return node;
      final fresh = node.withEndpoint(
        server: server,
        port: port,
        password: password,
      );
      AppLog.conn('Shendeng fresh ok: ${node.tag}');
      return fresh;
    } catch (e) {
      AppLog.error('Shendeng refresh failed: $e');
      return node;
    }
  }
}
