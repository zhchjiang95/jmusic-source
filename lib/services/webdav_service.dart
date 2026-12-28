import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WebDAV 连接配置
class WebDavConfig {
  final String url; // 如 http://192.168.1.10:8080 或 https://dav.jianguoyun.com/dav/Music
  final String username;
  final String password;
  final String name; // 用户自定义名称
  /// 手动选择要扫描的远程子目录路径列表（为空表示扫描整个根目录）
  final List<String> selectedDirs;

  const WebDavConfig({
    required this.url,
    required this.username,
    required this.password,
    this.name = 'WebDAV',
    this.selectedDirs = const [],
  });

  WebDavConfig copyWith({
    String? url,
    String? username,
    String? password,
    String? name,
    List<String>? selectedDirs,
  }) {
    return WebDavConfig(
      url: url ?? this.url,
      username: username ?? this.username,
      password: password ?? this.password,
      name: name ?? this.name,
      selectedDirs: selectedDirs ?? this.selectedDirs,
    );
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'username': username,
        'password': password,
        'name': name,
        'selectedDirs': selectedDirs,
      };

  factory WebDavConfig.fromJson(Map<String, dynamic> json) {
    final rawDirs = json['selectedDirs'];
    final dirs = rawDirs is List
        ? rawDirs.whereType<String>().where((s) => s.isNotEmpty).toList()
        : const <String>[];
    return WebDavConfig(
      url: json['url'] as String? ?? '',
      username: json['username'] as String? ?? '',
      password: json['password'] as String? ?? '',
      name: json['name'] as String? ?? 'WebDAV',
      selectedDirs: dirs,
    );
  }

  /// Basic Auth header（用户名与密码都为空时返回 null，支持免认证内网服务）
  String? get authHeader {
    if (username.isEmpty && password.isEmpty) return null;
    return 'Basic ${base64Encode(utf8.encode('$username:$password'))}';
  }

  /// 标准化 URL（确保末尾有 /）
  String get normalizedUrl => url.endsWith('/') ? url : '$url/';
}

/// WebDAV 远程文件/目录信息
class WebDavFile {
  /// 相对于服务器根或配置根的路径（以 `/` 开头，已解码为可读路径）
  final String href;
  /// 文件或目录名
  final String name;
  final int contentLength;
  final bool isDirectory;
  /// 创建/修改时间（Unix 秒，0 表示服务端未返回）
  final int timestampSecs;

  const WebDavFile({
    required this.href,
    required this.name,
    required this.contentLength,
    required this.isDirectory,
    this.timestampSecs = 0,
  });
}

/// WebDAV 服务 — 兼容标准 WebDAV（含 golang.org/x/net/webdav / video-server / 坚果云 / Nextcloud）
class WebDavService {
  static const _kConfigPrefKey = 'webdav_configs';
  static const _supportedExtensions = {
    'mp3',
    'flac',
    'wav',
    'ogg',
    'm4a',
    'aac',
    'wma',
    'ape',
  };

  final HttpClient _client = HttpClient();

  WebDavService() {
    _client.connectionTimeout = const Duration(seconds: 10);
  }

  /// 测试连接
  Future<bool> testConnection(WebDavConfig config) async {
    try {
      final files = await listFiles(config, '/');
      return files != null;
    } catch (_) {
      return false;
    }
  }

  /// 构造请求 URI：
  /// - 若 `path` 是从服务端 `<D:href>` 返回的绝对路径（如 `/dav/Music/晴天.mp3`），
  ///   基于 `config.url` 的 origin（scheme://host:port）拼接，避免把子路径拼重；
  /// - 若 `path` 是 `/` 或相对路径，基于 `config.url` 拼接；
  /// - 对中文、空格与特殊字符逐段做百分号编码。
  Uri _buildUri(WebDavConfig config, String path, {bool isFromHref = false}) {
    final baseUri = Uri.parse(config.normalizedUrl);
    String targetPath;

    if (isFromHref) {
      // 某些服务端 href 可能是完整 http(s):// URL
      if (path.startsWith('http://') || path.startsWith('https://')) {
        return Uri.parse(path);
      }
      targetPath = path.startsWith('/') ? path : '/$path';
    } else {
      final basePath = baseUri.path.endsWith('/')
          ? baseUri.path
          : '${baseUri.path}/';
      final cleanRel = path.startsWith('/') ? path.substring(1) : path;
      // 若传入路径已包含 basePath 前缀（例如已选目录存的是 href），直接按绝对路径使用
      if (basePath != '/' &&
          (path == basePath ||
              path == basePath.substring(0, basePath.length - 1) ||
              path.startsWith(basePath))) {
        targetPath = path;
      } else {
        targetPath = '$basePath$cleanRel';
      }
    }

    // 逐段编码路径，保留 `/` 分隔符，防止中文或空格目录导致 Uri.parse 异常
    final trailingSlash = targetPath.endsWith('/') && targetPath.length > 1;
    final segments = targetPath
        .split('/')
        .where((s) => s.isNotEmpty)
        .map((s) => Uri.encodeComponent(_safeDecode(s)))
        .toList();
    final encodedPath =
        '/${segments.join('/')}${trailingSlash ? '/' : ''}';

    return Uri(
      scheme: baseUri.scheme,
      host: baseUri.host,
      port: baseUri.hasPort ? baseUri.port : null,
      path: encodedPath,
    );
  }

  /// 列出指定目录下的文件与子目录（PROPFIND Depth: 1）
  Future<List<WebDavFile>?> listFiles(
    WebDavConfig config,
    String path, {
    bool isFromHref = false,
  }) async {
    try {
      final uri = _buildUri(config, path, isFromHref: isFromHref);
      final request = await _client.openUrl('PROPFIND', uri);
      final auth = config.authHeader;
      if (auth != null) {
        request.headers.set('Authorization', auth);
      }
      request.headers.set('Depth', '1');
      request.headers.set('Content-Type', 'application/xml; charset=utf-8');
      request.write('''<?xml version="1.0" encoding="utf-8"?>
<d:propfind xmlns:d="DAV:">
  <d:prop>
    <d:displayname/>
    <d:getcontentlength/>
    <d:resourcetype/>
    <d:creationdate/>
    <d:getlastmodified/>
  </d:prop>
</d:propfind>''');

      final response = await request.close();
      if (response.statusCode != 207) {
        debugPrint('[WebDAV] PROPFIND 失败: HTTP ${response.statusCode} ($uri)');
        return null;
      }

      final body = await response.transform(utf8.decoder).join();
      return _parseMultiStatus(body, uri.path);
    } catch (e) {
      debugPrint('[WebDAV] listFiles 错误 ($path): $e');
      return null;
    }
  }

  /// 仅列出指定路径下的直接子目录（按名称排序，供手动选择目录弹窗使用）
  Future<List<WebDavFile>?> listSubdirectories(
    WebDavConfig config,
    String path, {
    bool isFromHref = false,
  }) async {
    final files = await listFiles(config, path, isFromHref: isFromHref);
    if (files == null) return null;
    final dirs = files.where((f) => f.isDirectory).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return dirs;
  }

  /// 递归列出指定目录下的所有音频文件（带访问记录防止软链/循环死递归）
  Future<List<WebDavFile>> listAllAudioFiles(
    WebDavConfig config,
    String basePath, {
    bool isFromHref = false,
    Set<String>? visitedDirs,
  }) async {
    final visited = visitedDirs ?? <String>{};
    final normKey = _normalizePathForCompare(
      _buildUri(config, basePath, isFromHref: isFromHref).path,
    );
    if (!visited.add(normKey)) return [];

    final result = <WebDavFile>[];
    final files = await listFiles(config, basePath, isFromHref: isFromHref);
    if (files == null) return result;

    for (final file in files) {
      if (file.isDirectory) {
        final subFiles = await listAllAudioFiles(
          config,
          file.href,
          isFromHref: true,
          visitedDirs: visited,
        );
        result.addAll(subFiles);
      } else {
        final ext = file.name.contains('.')
            ? file.name.split('.').last.toLowerCase()
            : '';
        if (_supportedExtensions.contains(ext)) {
          result.add(file);
        }
      }
    }
    return result;
  }

  /// 下载文件到本地缓存，返回本地路径
  Future<String> downloadToCache(
    WebDavConfig config,
    String remotePath, {
    void Function(double progress)? onProgress,
  }) async {
    final cacheDir = await _getCacheDir();
    final ext = remotePath.contains('.')
        ? remotePath.split('.').last.toLowerCase()
        : 'mp3';
    final hash =
        '${config.url}|$remotePath'.hashCode.toUnsigned(32).toRadixString(16);
    final localPath = '${cacheDir.path}/$hash.$ext';

    final localFile = File(localPath);
    if (await localFile.exists()) {
      return localPath;
    }

    final uri = _buildUri(config, remotePath, isFromHref: true);
    final request = await _client.getUrl(uri);
    final auth = config.authHeader;
    if (auth != null) {
      request.headers.set('Authorization', auth);
    }

    final response = await request.close();
    if (response.statusCode != 200) {
      throw Exception('下载失败: HTTP ${response.statusCode}');
    }

    final totalBytes = response.contentLength;
    int receivedBytes = 0;
    final sink = localFile.openWrite();

    await for (final chunk in response) {
      sink.add(chunk);
      receivedBytes += chunk.length;
      if (onProgress != null && totalBytes > 0) {
        onProgress(receivedBytes / totalBytes);
      }
    }
    await sink.close();

    return localPath;
  }

  /// 获取缓存目录
  Future<Directory> _getCacheDir() async {
    final appDir = await getApplicationCacheDirectory();
    final cacheDir = Directory('${appDir.path}/webdav_cache');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  /// 清理缓存
  Future<void> clearCache() async {
    final cacheDir = await _getCacheDir();
    if (await cacheDir.exists()) {
      await cacheDir.delete(recursive: true);
    }
  }

  /// 获取缓存大小（字节）
  Future<int> getCacheSize() async {
    final cacheDir = await _getCacheDir();
    if (!await cacheDir.exists()) return 0;
    int size = 0;
    await for (final entity in cacheDir.list(recursive: true)) {
      if (entity is File) {
        size += await entity.length();
      }
    }
    return size;
  }

  // ─── 持久化配置 ─────────────────────────────────────────────────────

  /// 保存配置列表
  static Future<void> saveConfigs(List<WebDavConfig> configs) async {
    final prefs = await SharedPreferences.getInstance();
    final json = configs.map((c) => jsonEncode(c.toJson())).toList();
    await prefs.setStringList(_kConfigPrefKey, json);
  }

  /// 读取配置列表
  static Future<List<WebDavConfig>> loadConfigs() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_kConfigPrefKey);
    if (list == null) return [];
    return list
        .map((s) => WebDavConfig.fromJson(
              jsonDecode(s) as Map<String, dynamic>,
            ))
        .toList();
  }

  // ─── XML 解析（兼容大小写前缀如 <D:...> / <d:...> / 无前缀） ──────────

  String _safeDecode(String input) {
    try {
      return Uri.decodeComponent(input);
    } catch (_) {
      return input;
    }
  }

  String _unescapeXml(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .trim();
  }

  String _normalizePathForCompare(String path) {
    final decoded = _safeDecode(path);
    var p = decoded.startsWith('/') ? decoded : '/$decoded';
    while (p.length > 1 && p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    return p;
  }

  /// 解析 WebDAV 时间字符串（支持 ISO-8601 / RFC 3339 与 RFC 1123 HTTP-date）
  int _parseWebDavTimestamp(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return 0;
    // 1. 尝试 ISO-8601 (creationdate，如 2026-10-28T10:20:30Z)
    final iso = DateTime.tryParse(text);
    if (iso != null) {
      return iso.millisecondsSinceEpoch ~/ 1000;
    }
    // 2. 尝试 HTTP-date (getlastmodified，如 Wed, 28 Oct 2026 10:20:30 GMT)
    try {
      final dt = HttpDate.parse(text);
      return dt.millisecondsSinceEpoch ~/ 1000;
    } catch (_) {
      return 0;
    }
  }

  /// 解析 PROPFIND 207 Multi-Status 响应
  List<WebDavFile> _parseMultiStatus(String xml, String requestedEncodedPath) {
    final results = <WebDavFile>[];

    // 支持任意命名空间前缀（<D:response> / <d:response> / <response> 等）
    final responseRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?response\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?response>',
      dotAll: true,
      caseSensitive: false,
    );
    final hrefRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?href\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?href>',
      dotAll: true,
      caseSensitive: false,
    );
    final nameRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?displayname\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?displayname>',
      dotAll: true,
      caseSensitive: false,
    );
    final lengthRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?getcontentlength\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?getcontentlength>',
      dotAll: true,
      caseSensitive: false,
    );
    final createdRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?creationdate\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?creationdate>',
      dotAll: true,
      caseSensitive: false,
    );
    final modifiedRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?getlastmodified\b[^>]*>(.*?)</(?:[a-zA-Z0-9_-]+:)?getlastmodified>',
      dotAll: true,
      caseSensitive: false,
    );
    final collectionRegex = RegExp(
      r'<(?:[a-zA-Z0-9_-]+:)?collection\b[^>]*/?>',
      caseSensitive: false,
    );

    final normalizedBase = _normalizePathForCompare(requestedEncodedPath);

    for (final match in responseRegex.allMatches(xml)) {
      final block = match.group(1) ?? '';

      final rawHref = _unescapeXml(hrefRegex.firstMatch(block)?.group(1) ?? '');
      if (rawHref.isEmpty) continue;

      // 提取路径部分（兼容返回完整 http(s)://... href 的服务端）
      String hrefPath = rawHref;
      if (rawHref.startsWith('http://') || rawHref.startsWith('https://')) {
        hrefPath = Uri.tryParse(rawHref)?.path ?? rawHref;
      }

      // 跳过当前目录自身
      final normalizedHref = _normalizePathForCompare(hrefPath);
      if (normalizedHref == normalizedBase) {
        continue;
      }

      final displayName =
          _unescapeXml(nameRegex.firstMatch(block)?.group(1) ?? '');
      final lengthStr =
          _unescapeXml(lengthRegex.firstMatch(block)?.group(1) ?? '0');
      final isDir = collectionRegex.hasMatch(block);

      final createdStr =
          _unescapeXml(createdRegex.firstMatch(block)?.group(1) ?? '');
      final modifiedStr =
          _unescapeXml(modifiedRegex.firstMatch(block)?.group(1) ?? '');
      var ts = _parseWebDavTimestamp(createdStr);
      if (ts == 0) {
        ts = _parseWebDavTimestamp(modifiedStr);
      }

      final pathSegments =
          normalizedHref.split('/').where((s) => s.isNotEmpty).toList();
      final fallbackName = pathSegments.isNotEmpty ? pathSegments.last : '';
      final name = displayName.isNotEmpty ? displayName : fallbackName;
      if (name.isEmpty) continue;

      results.add(WebDavFile(
        href: normalizedHref,
        name: name,
        contentLength: int.tryParse(lengthStr) ?? 0,
        isDirectory: isDir,
        timestampSecs: ts,
      ));
    }

    return results;
  }
}
