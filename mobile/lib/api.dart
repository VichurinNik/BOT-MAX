import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

class ApiError implements Exception {
  const ApiError(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class ShopApi {
  Future<dynamic> get(String path);
  Future<dynamic> post(String path, [Json? body]);
  Future<dynamic> put(String path, [Json? body]);
  Future<void> delete(String path);
  Future<void> logout();
  bool get isDemo;

  Future<List<Json>> all(String path) async {
    final result = <Json>[];
    final separator = path.contains('?') ? '&' : '?';
    for (var page = 1; ; page++) {
      final data = await get('$path${separator}page=$page&size=100');
      if (data is! Json || data['items'] is! List || data['total'] is! int)
        throw _invalid;
      final items = data['items'] as List;
      for (final item in items) {
        if (item is! Json) throw _invalid;
        result.add(item);
      }
      if (result.length >= data['total']) return result;
      if (items.isEmpty) throw _invalid;
    }
  }
}

const _invalid = ApiError(
  'Неожиданный ответ сервера. Проверьте адрес и версию магазина.',
);
const _expired = ApiError('Сеанс истёк. Войдите снова.');
const _storageError = ApiError('Нет доступа к защищённому хранилищу телефона.');

class RealApi extends ShopApi {
  RealApi._(this._origin, this._onExpired);
  static const _storage = FlutterSecureStorage();
  static const _key = 'ownerSession';
  final String _origin;
  final VoidCallback _onExpired;
  String? _access;
  String? _refresh;
  Future<void>? _renewing;
  bool _ended = false;
  @override
  bool get isDemo => false;

  static String _validate(String value) {
    final input = value.trim();
    final uri = Uri.tryParse(input);
    const allowAdb = kDebugMode && bool.fromEnvironment('ALLOW_ADB_HTTP');
    if (uri == null ||
        uri.host.isEmpty ||
        uri.host.contains('%') ||
        !(uri.scheme == 'https' ||
            (allowAdb && uri.scheme == 'http' && uri.host == '127.0.0.1')) ||
        !RegExp(
          r'^https?://[^/@?#\s\\]+/?$',
          caseSensitive: false,
        ).hasMatch(input) ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const ApiError(
        'Укажите адрес сервера вида https://shop.example без пути.',
      );
    }
    return uri.origin;
  }

  static Future<RealApi> login(
    String origin,
    String password,
    String code,
    VoidCallback onExpired,
  ) async {
    final api = RealApi._(_validate(origin), onExpired);
    final response = await api._send('POST', 'auth/login', {
      'userName': 'owner',
      'password': password,
      'code': code,
    });
    if (response.statusCode == 401)
      throw const ApiError('Проверьте пароль и одноразовый код.');
    await api._save(_decode(response));
    return api;
  }

  static Future<RealApi?> restore(VoidCallback onExpired) async {
    try {
      final value = await _storage.read(key: _key);
      if (value == null) return null;
      final data = jsonDecode(value);
      return RealApi._(_validate(data['origin']), onExpired)
        .._refresh = data['refreshToken'] as String;
    } catch (_) {
      throw _storageError;
    }
  }

  Future<void> _save(dynamic data) async {
    if (data is! Json ||
        data['accessToken'] is! String ||
        data['refreshToken'] is! String ||
        data['accessToken'] == '' ||
        data['refreshToken'] == '')
      throw _invalid;
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'origin': _origin,
          'refreshToken': data['refreshToken'],
        }),
      );
    } catch (_) {
      throw _storageError;
    }
    _access = data['accessToken'];
    _refresh = data['refreshToken'];
  }

  Future<http.Response> _send(
    String method,
    String path,
    Json? body, [
    String? token,
  ]) async {
    final url = Uri.parse('$_origin/api/v1/$path');
    if (url.origin != _origin || !url.path.startsWith('/api/v1/'))
      throw _invalid;
    final req = http.Request(method, url)..followRedirects = false;
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json; charset=utf-8';
      req.bodyBytes = utf8.encode(jsonEncode(body));
    }
    final client = http.Client();
    try {
      return await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
    } on Exception {
      throw ApiError(
        method == 'GET' || path.startsWith('auth/')
            ? 'Не удалось связаться с сервером. Проверьте подключение.'
            : 'Связь прервалась. Обновите данные перед повтором действия.',
      );
    } finally {
      client.close();
    }
  }

  static dynamic _decode(http.Response response) {
    final status = response.statusCode;
    if (status == 429)
      throw const ApiError('Слишком много запросов. Попробуйте позже.');
    if (status >= 500)
      throw const ApiError('Ошибка сервера. Обновите данные перед повтором.');
    if (status >= 300 && status < 400)
      throw const ApiError('Переадресация запрещена. Проверьте адрес сервера.');
    dynamic data;
    try {
      if (response.bodyBytes.isNotEmpty)
        data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      if (status < 300) throw _invalid;
    }
    if (status >= 400) {
      if (data is Json && data['detail'] is String)
        throw ApiError(data['detail']);
      throw ApiError('Запрос отклонён ($status). Обновите данные.');
    }
    return data;
  }

  Future<void> _end({required bool notify}) async {
    if (_ended) return;
    _ended = true;
    _access = _refresh = null;
    try {
      await _storage.delete(key: _key);
    } catch (_) {
      throw _storageError;
    } finally {
      if (notify) _onExpired();
    }
  }

  Future<void> _renew() async {
    final response = await _send('POST', 'auth/refresh', {
      'refreshToken': _refresh,
    });
    if (response.statusCode == 401) {
      await _end(notify: true);
      throw _expired;
    }
    if (_ended) throw _expired;
    await _save(_decode(response));
  }

  Future<void> _refreshOnce() =>
      _renewing ??= _renew().whenComplete(() => _renewing = null);

  Future<dynamic> _request(String method, String path, Json? body) async {
    if (_ended) throw _expired;
    if (_access == null) await _refreshOnce();
    final used = _access;
    var response = await _send(method, path, body, used);
    if (_ended) throw _expired;
    // Authentication rejects 401 before the application transaction starts.
    if (response.statusCode == 401) {
      if (_access == used) await _refreshOnce();
      response = await _send(method, path, body, _access);
      if (_ended) throw _expired;
      if (response.statusCode == 401) {
        await _end(notify: true);
        throw _expired;
      }
    }
    return _decode(response);
  }

  @override
  Future<dynamic> get(String path) => _request('GET', path, null);
  @override
  Future<dynamic> post(String path, [Json? body]) =>
      _request('POST', path, body);
  @override
  Future<dynamic> put(String path, [Json? body]) => _request('PUT', path, body);

  @override
  Future<void> delete(String path) async {
    await _request('DELETE', path, null);
  }

  @override
  Future<void> logout() async {
    try {
      await post('auth/logout');
    } on ApiError {
      throw const ApiError('Не удалось подтвердить отзыв сеансов на сервере.');
    } finally {
      try {
        await _renewing;
      } on ApiError {
        /* Clear local credentials even offline. */
      }
      await _end(notify: false);
    }
  }
}
