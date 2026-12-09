import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';

import '../../plug/network_proxy/network_proxy_state.dart';
import '../utils/app_logger.dart';
import 'jenkins_proxy_adapter.dart';

/// Jenkins 鉴权方式。
enum JenkinsAuthKind { token, password }

/// Jenkins 凭证（用户名 + token 或 password）。
class JenkinsCredentials {
  const JenkinsCredentials({
    required this.username,
    required this.secret,
    required this.kind,
  });

  final String username;
  final String secret;
  final JenkinsAuthKind kind;

  String get basicAuthHeader {
    final raw = '$username:$secret';
    return 'Basic ${base64Encode(utf8.encode(raw))}';
  }
}

/// 创建一个绑定到 [baseUrl] + [credentials] 的 Dio 客户端。
///
/// 关键定制：
/// - 自动 Basic Auth；
/// - **会话 Cookie**：Jenkins CSRF crumb 常与 `Set-Cookie` 会话绑定，仅带 Basic Auth 不带 Cookie
///   时 POST 会一直 **403**。此处挂 [CookieManager]，使 `/crumbIssuer` 与构建触发共用会话；
/// - `validateStatus` 放宽到 4xx 之外才抛错（让上层根据 status 判断）；
/// - 注入 `User-Agent` 与必要 header；
/// - 默认 30s 超时（实时日志拉取等长流另行设置）；
/// - 简洁日志拦截器（仅记录方法 + URL + status，避免泄露凭证）。
Dio buildJenkinsDio({
  required String baseUrl,
  required JenkinsCredentials credentials,
  NetworkProxyState networkProxy = NetworkProxyState.defaults,
  Duration connectTimeout = const Duration(seconds: 10),
  Duration receiveTimeout = const Duration(seconds: 30),
  Duration sendTimeout = const Duration(seconds: 30),
}) {
  final normalized = baseUrl.endsWith('/')
      ? baseUrl.substring(0, baseUrl.length - 1)
      : baseUrl;
  final dio = Dio(
    BaseOptions(
      baseUrl: normalized,
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      sendTimeout: sendTimeout,
      followRedirects: true,
      headers: {
        'User-Agent': 'Deployment-Tool/1.0 (Flutter)',
        'Accept': 'application/json, text/plain;q=0.8, */*;q=0.5',
        'Authorization': credentials.basicAuthHeader,
      },
      responseType: ResponseType.json,
      validateStatus: (status) => status != null && status < 500,
    ),
  );
  final cookieJar = CookieJar();
  _cookieJars[dio] = cookieJar;
  dio.interceptors.add(CookieManager(cookieJar));
  dio.interceptors.add(_LightLogInterceptor());
  attachJenkinsNetworkProxy(dio, networkProxy);
  return dio;
}

// 通过 Expando 把 CookieJar 挂到对应 Dio 上，让 jenkins_api 在 CSRF/session 失效时
// 能把陈旧的 JSESSIONID 一并清掉，避免新 crumb 仍配旧 cookie 继续被服务端 403。
final Expando<CookieJar> _cookieJars = Expando<CookieJar>('jenkinsCookieJar');

CookieJar? jenkinsCookieJarOf(Dio dio) => _cookieJars[dio];

class _LightLogInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    appLogger.t('→ ${options.method} ${options.uri}');
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    appLogger.t('← ${response.statusCode} ${response.requestOptions.uri}');
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    appLogger.w(
      '✗ ${err.requestOptions.method} ${err.requestOptions.uri} · ${err.message}',
    );
    handler.next(err);
  }
}

/// 把 Dio 错误标准化为 [JenkinsException]，便于 UI 层统一处理。
JenkinsException toJenkinsException(Object error) {
  if (error is JenkinsException) return error;
  if (error is DioException) {
    final response = error.response;
    final code = response?.statusCode;
    final bodyText = _responseBodyText(response?.data);
    final bodyHint = _bodyHint(bodyText);
    if (_isProxyCertificateRequired(error)) {
      return JenkinsException(
        message: 'HTTPS 解密抓包需要先在手机安装并完全信任根证书',
        statusCode: 428,
        cause: error,
        body: bodyText,
        proxyCertificateRequired: true,
      );
    }
    final fromJenkins = response == null || _looksLikeJenkinsResponse(response);
    final hint = switch (code) {
      401 || 403 when !fromJenkins => _withBodyHint(
        '请求被 Jenkins 前面的网关或防火墙拦截，没有到达 Jenkins，常见原因是 IP 白名单',
        bodyHint,
      ),
      401 => _withBodyHint('鉴权失败：请检查用户名 / Token / 密码', bodyHint),
      403 =>
        bodyHint == null
            ? '权限不足：当前用户无访问该资源的权限，或 Jenkins CSRF crumb 校验失败'
            : '权限不足 / CSRF 校验失败：$bodyHint',
      404 => '资源不存在：请确认 Jenkins URL 与 Job 路径',
      _ => null,
    };
    return JenkinsException(
      message: hint ?? error.message ?? '网络请求失败',
      statusCode: code,
      cause: error,
      body: bodyText,
    );
  }
  return JenkinsException(message: error.toString(), cause: error);
}

/// 响应是不是 Jenkins（或它内置的 Jetty）自己回的。
///
/// 实测：Jenkins 页面级的 401 / 403 带 `X-Jenkins`、`X-Jenkins-Session`；Basic Auth 失败的 401
/// 由 Jetty 直接回，不带 `X-Jenkins`，但带 `WWW-Authenticate: Basic realm="Jenkins"` 和
/// `Server: Jetty(...)`。这些都没有，才认为是 Jenkins 前面的网关 / 防火墙回的。
bool _looksLikeJenkinsResponse(Response<dynamic> response) {
  final headers = response.headers;
  if (headers.value('x-jenkins') != null ||
      headers.value('x-jenkins-session') != null ||
      headers.value('x-hudson') != null) {
    return true;
  }
  final auth = headers.value('www-authenticate') ?? '';
  if (auth.toLowerCase().contains('jenkins')) return true;
  final server = headers.value('server') ?? '';
  return server.toLowerCase().startsWith('jetty');
}

/// 把响应体转成文字：JSON 对象优先取 message / error 字段，其余 JSON 原样序列化。
String? _responseBodyText(Object? data) {
  if (data == null) return null;
  if (data is String) return data.trim();
  if (data is Map) {
    for (final key in const ['message', 'error']) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
  }
  if (data is Map || data is List) {
    try {
      return jsonEncode(data);
    } catch (_) {
      return data.toString();
    }
  }
  return data.toString();
}

/// 提示里展示的响应内容：HTML 页面去掉标签只留文字，超过 500 字截断。
String? _bodyHint(String? bodyText) {
  if (bodyText == null || bodyText.isEmpty) return null;
  var text = bodyText;
  final lower = text.toLowerCase();
  if (lower.startsWith('<!doctype html') || lower.contains('<html')) {
    text = text
        .replaceAll(
          RegExp(
            r'<(script|style)[^>]*>.*?</\1>',
            caseSensitive: false,
            dotAll: true,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return null;
  }
  return text.length > 500 ? '${text.substring(0, 500)}...' : text;
}

String _withBodyHint(String hint, String? bodyHint) =>
    bodyHint == null ? hint : '$hint：$bodyHint';

bool _isProxyCertificateRequired(DioException error) {
  if (error.response?.statusCode == 428) return true;
  final headers = error.response?.headers;
  if (headers?.value('x-deployment-proxy-certificate-required') == '1') {
    return true;
  }
  final err = error.error;
  if (err is Object) {
    final text = err.toString();
    return text.contains('Proxy failed to establish tunnel') &&
        text.contains('428 Certificate Required');
  }
  return false;
}

class JenkinsException implements Exception {
  JenkinsException({
    required this.message,
    this.statusCode,
    this.body,
    this.cause,
    this.proxyCertificateRequired = false,
  });

  final String message;
  final int? statusCode;
  final String? body;
  final Object? cause;
  final bool proxyCertificateRequired;

  @override
  String toString() => 'JenkinsException(${statusCode ?? '-'}): $message';
}
