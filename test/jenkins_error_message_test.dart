import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:deployment/core/http/jenkins_http_client.dart';

DioException _badResponse(
  int status,
  Object? data, {
  Map<String, List<String>> headers = const {},
}) {
  final options = RequestOptions(path: '/api/json');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: options,
      statusCode: status,
      data: data,
      headers: Headers.fromMap(headers),
    ),
  );
}

const _jenkinsHeaders = {
  'x-jenkins': ['2.580.2'],
};

void main() {
  test('网关返回 JSON 的 403：说明被网关拦截并带上 message', () {
    final e = toJenkinsException(
      _badResponse(403, {
        'message': 'Your network is not allowed to open this page',
        'request_id': 'abc',
      }),
    );
    expect(e.statusCode, 403);
    expect(
      e.message,
      '请求被 Jenkins 前面的网关或防火墙拦截，没有到达 Jenkins，常见原因是 IP 白名单：'
      'Your network is not allowed to open this page',
    );
  });

  test('网关返回没有 message 的 JSON：整段 JSON 带上', () {
    final e = toJenkinsException(_badResponse(401, {'code': 7}));
    expect(e.message, endsWith('常见原因是 IP 白名单：{"code":7}'));
  });

  test('Jenkins 返回的 403：保留权限 / CSRF 提示，HTML 只留文字', () {
    final e = toJenkinsException(
      _badResponse(
        403,
        '<html><head><style>p{}</style></head><body><h2>HTTP ERROR 403</h2>'
        '<p>No valid crumb was included in the request</p></body></html>',
        headers: _jenkinsHeaders,
      ),
    );
    expect(
      e.message,
      '权限不足 / CSRF 校验失败：HTTP ERROR 403 No valid crumb was included in the request',
    );
  });

  test('Jenkins 返回的空 403：沿用原来的提示', () {
    final e = toJenkinsException(
      _badResponse(403, '', headers: _jenkinsHeaders),
    );
    expect(e.message, '权限不足：当前用户无访问该资源的权限，或 Jenkins CSRF crumb 校验失败');
  });

  test('返回字符串的 403（不是 Jenkins 回的）：带上原文', () {
    final e = toJenkinsException(_badResponse(403, 'Forbidden by WAF'));
    expect(e.message, endsWith('常见原因是 IP 白名单：Forbidden by WAF'));
  });

  test('Jenkins 返回的 401：鉴权失败提示并带上内容', () {
    final e = toJenkinsException(
      _badResponse(
        401,
        'Invalid password/token for user: alice',
        headers: _jenkinsHeaders,
      ),
    );
    expect(
      e.message,
      '鉴权失败：请检查用户名 / Token / 密码：Invalid password/token for user: alice',
    );
  });

  test('Basic Auth 失败的 401（Jetty 回、不带 X-Jenkins）：仍判为鉴权失败', () {
    final e = toJenkinsException(
      _badResponse(
        401,
        'Unauthorized',
        headers: {
          'www-authenticate': ['Basic realm="Jenkins", charset="UTF-8"'],
          'server': ['Jetty(12.1.14)'],
        },
      ),
    );
    expect(e.message, '鉴权失败：请检查用户名 / Token / 密码：Unauthorized');
  });

  test('超长内容截断到 500 字', () {
    final e = toJenkinsException(
      _badResponse(403, 'x' * 800, headers: _jenkinsHeaders),
    );
    expect(e.message, endsWith('${'x' * 500}...'));
  });
}
