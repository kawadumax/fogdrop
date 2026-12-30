import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

class ImportPlan {
  const ImportPlan(this.drops, this.issues);
  final List<ImportDrop> drops;
  final List<String> issues;
}

class ImportDrop {
  const ImportDrop(this.relative, this.id, this.title, this.body, this.tags);
  final String relative, id, title, body;
  final List<String> tags;
  Map<String, Object> get createPayload => {
    'id': id,
    'content': {'title': title, 'body': body, 'tags': tags},
  };
}

Future<ImportPlan> planLogseq(
  Directory graph, {
  required String graphId,
  required String section,
}) async {
  if (!await graph.exists())
    throw FormatException('Graph directory not found.');
  final candidates = <({String relative, File file})>[];
  final issues = <String>[];
  var foundSection = false;
  for (final folder in ['pages', 'journals']) {
    if (section != 'all' && section != folder) continue;
    final path = p.join(graph.path, folder);
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.directory) {
      continue;
    }
    foundSection = true;
    final dir = Directory(path);
    await for (final item in dir.list(recursive: true, followLinks: false)) {
      if (item is! File || !item.path.toLowerCase().endsWith('.md')) continue;
      final inside = p.split(p.relative(item.path, from: dir.path)).join('/');
      final rel = '$folder/$inside';
      candidates.add((relative: rel, file: item));
    }
  }
  if (!foundSection) {
    throw FormatException(
      'No selected pages/ or journals/ directory. '
      'Select the root of a Logseq Markdown file graph.',
    );
  }

  candidates.sort((a, b) => a.relative.compareTo(b.relative));
  final drops = <ImportDrop>[];
  final titles = <String, String>{};
  for (final candidate in candidates) {
    final path = candidate.relative;
    try {
      final bytes = await candidate.file.length();
      if (bytes > 16 * 1024 + 3) {
        issues.add('$path: more than 16 KiB; split before importing.');
        continue;
      }
      var body = utf8.decode(await candidate.file.readAsBytes());
      if (body.startsWith('\uFEFF')) body = body.substring(1);
      if (body.contains('\u0000') || utf8.encode(body).length > 16 * 1024) {
        issues.add('$path: invalid Markdown bytes or more than 16 KiB.');
        continue;
      }
      final stem = path.split('/').last;
      final rawTitle = stem.substring(0, stem.length - 3);
      final title = _title(body, rawTitle, path.startsWith('journals/'));
      if (title.isEmpty ||
          title.contains('\u0000') ||
          utf8.encode(title).length > 512) {
        issues.add('$path: title is blank or exceeds 512 UTF-8 bytes.');
        continue;
      }
      final titleKey = title.toLowerCase();
      if (titles.containsKey(titleKey)) {
        issues.add(
          '$path: its title matches ${titles[titleKey]}; rename one page.',
        );
        continue;
      }
      titles[titleKey] = path;
      drops.add(
        ImportDrop(path, stableImportId(graphId, path), title, body, const [
          'logseq',
        ]),
      );
    } on FileSystemException {
      issues.add('$path: could not read the file.');
    } on FormatException {
      issues.add('$path: the file is not valid UTF-8.');
    }
  }
  return ImportPlan(drops, issues);
}

String _title(String body, String stem, bool journal) {
  if (journal) {
    final day = RegExp(r'^(\d{4})[_-](\d{2})[_-](\d{2})$').firstMatch(stem);
    if (day != null) {
      final value = '${day[1]}-${day[2]}-${day[3]}';
      final parsed = DateTime.tryParse(value);
      if (parsed != null && parsed.toIso8601String().startsWith(value)) {
        return value;
      }
    }
  }
  // Logseq's page property must appear before ordinary Markdown content.
  for (final line in const LineSplitter().convert(body)) {
    if (line.trim().isEmpty) continue;
    final property = RegExp(r'^([\w.-]+)::\s*(.*)$').firstMatch(line);
    if (property == null) break;
    if (property[1]!.toLowerCase() == 'title' &&
        property[2]!.trim().isNotEmpty) {
      return property[2]!.trim();
    }
  }
  return stem.replaceAll('___', '/').trim();
}

String stableImportId(String graph, String relative) {
  final input = jsonEncode(['fogdrop-logseq-v1', graph, relative]);
  final bytes = sha256.convert(utf8.encode(input)).bytes.take(16).toList();
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

Uri validateTarget(String raw, {required bool local}) {
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['', '/'].contains(uri.path)) {
    throw const FormatException(
      'Use a Fogdrop origin without a path, credentials or query.',
    );
  }
  if (local
      ? !(uri.scheme == 'http' && uri.host == '127.0.0.1')
      : uri.scheme != 'https') {
    throw const FormatException(
      'HTTPS required (or explicit --local for http://127.0.0.1).',
    );
  }
  return uri;
}

class ImportClient {
  ImportClient(this.target, this.token, {required this.local, HttpClient? http})
    : _http = http ?? HttpClient() {
    _http.connectionTimeout = const Duration(seconds: 10);
  }

  final Uri target;
  final String token;
  final bool local;
  final HttpClient _http;

  Future<int> create(ImportDrop drop) async {
    final path = target.replace(path: '/api/v1/drops');
    final request = await _http.postUrl(path);
    request.followRedirects = false;
    request.headers
      ..contentType = ContentType.json
      ..set('Accept', 'application/json')
      ..set('Origin', target.origin);
    if (local) {
      request.headers.set('Authorization', 'Bearer $token');
    } else {
      request.headers.set('CF-Access-Token', token);
    }
    request.add(utf8.encode(jsonEncode(drop.createPayload)));
    final response = await request.close().timeout(const Duration(seconds: 20));
    final status = response.statusCode;
    // Do not print response bodies, which can contain private Drop content.
    if (status == 200 || status == 201) {
      if (response.headers.contentType?.mimeType != 'application/json') {
        throw const FormatException(
          'Target did not return a Fogdrop JSON response.',
        );
      }
      final data = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        if (data.length + chunk.length > 128 * 1024) {
          throw const FormatException('Unexpectedly large Fogdrop response.');
        }
        data.addAll(chunk);
      }
      final payload = jsonDecode(utf8.decode(data));
      if (payload is! Map || payload['id'] != drop.id) {
        throw const FormatException(
          'Fogdrop response ID did not match the import.',
        );
      }
    }
    return status;
  }

  void close() => _http.close(force: true);
}
