import 'package:odoo_auto_config/templates/nginx_templates.dart';

/// Reads and edits the text of an nginx conf, which may be hand-written.
class NginxConf {
  // `proxy_pass http://host:PORT` and upstream `server host:PORT`, not commented.
  // A `#` inside a word, as in `/#/app`, does not start a comment.
  static final _proxyPort = RegExp(
      r'(?<=^(?:[^#\n]|(?<=[^\s;{}])#)*)((?:proxy_pass\s+https?://|\bserver\s+)(\[[^\]\s]+\]|[^\s:;/#\[]+):)(\d+)',
      multiLine: true);

  // The argument of `proxy_pass` or of an upstream `server`. What is readable
  // here must be what [_proxyPort] can replace.
  static final _target =
      RegExp(r'^(?:https?://)?(?:\[[^\]\s]+\]|[^\s:;/#\["]+):(\d+)(?![^\s/$?])');
  static final _include = RegExp(r'\binclude\s');

  // The first segment of the path, also after a modifier or in a group:
  // `^~ /websocket`, `~ ^/(websocket|longpolling)`. Not `/chat/websocket`.
  static final _longpollingPath = _firstSegment('longpolling');
  static final _websocketPath = _firstSegment('websocket');
  // A quoted path or regular expression that may be one of them.
  static final _unknownPath =
      RegExp(r'^[^/]*[~"' "'" r'].*(?:longpolling|websocket)', caseSensitive: false);
  static RegExp _firstSegment(String name) =>
      RegExp('^(?:[=~*^]+\\s*)?\\^?/(?:\\((?:[\\w/]+\\|)*)?$name(?![\\w-])');

  static final _upstreamName = RegExp(r'^https?://([^\s:/]+)(?![^/])');

  static String _withoutComments(String content) => content.replaceAllMapped(
      RegExp(r'(^|[\s;{}])#.*', multiLine: true), (m) => m[1]!);

  static Set<int> ports(String content) =>
      {for (final m in _proxyPort.allMatches(content)) int.parse(m[3]!)};

  /// The argument and the body of every `[keyword] … { … }`.
  static Iterable<(String, String)> _blocks(
      String text, String keyword) sync* {
    for (final m in RegExp('\\b$keyword\\s([^{};]*)\\{').allMatches(text)) {
      var end = m.end;
      for (var depth = 1; depth > 0 && end < text.length; end++) {
        if (text[end] == '{') depth++;
        if (text[end] == '}') depth--;
      }
      yield (m[1]!.trim(), text.substring(m.end, end));
    }
  }

  /// The ports behind `location /` and `location /longpolling/` (or
  /// `/websocket`, when that goes to a port of its own). Null when there is none,
  /// or when it leads to different ones.
  static ({int? httpPort, int? lpPort}) odooPorts(String content) {
    final (:http, :lp) = _odooTargets(content);
    return (
      httpPort: http.length == 1 ? http.single : null,
      lpPort: lp.length == 1 ? lp.single : null,
    );
  }

  /// Every port that the two sites lead to; null stands for a target whose port
  /// is not in this file.
  static ({Set<int?> http, Set<int?> lp}) _odooTargets(String content) {
    final text = _withoutComments(content);
    final upstreams = _upstreams(text);
    final http = <int?>{};
    final lp = <int?>{};
    final websocket = <int?>{};
    final unknown = <int?>{};
    for (final (path, body) in _blocks(text, 'location')) {
      final found = path == '/'
          ? http
          : _longpollingPath.hasMatch(path)
              ? lp
              : _websocketPath.hasMatch(path)
                  ? websocket
                  : _unknownPath.hasMatch(path)
                      ? unknown
                      : null;
      if (found == null) continue;
      final targets = _targets(body, upstreams);
      if (targets.isEmpty && _include.hasMatch(body)) found.add(null);
      found.addAll(targets);
    }
    if (lp.isEmpty) lp.addAll(websocket.difference(http));
    if (websocket.contains(null) || unknown.contains(null)) lp.add(null);
    return (http: http, lp: lp);
  }

  static Iterable<String> _arguments(String body, String directive) =>
      RegExp('\\b$directive\\s+([^;]+);')
          .allMatches(body)
          .map((m) => m[1]!.trim());

  static int? _portOf(String argument) =>
      int.tryParse(_target.firstMatch(argument)?[1] ?? '');

  static Map<String, Set<int?>> _upstreams(String text) => {
        for (final (name, body) in _blocks(text, 'upstream'))
          name: {
            ..._arguments(body, 'server').map(_portOf),
            if (_include.hasMatch(body)) null,
          },
      };

  /// Where every proxy_pass in [body] leads to; null for one that is unclear.
  static Set<int?> _targets(String body, Map<String, Set<int?>> upstreams) {
    final found = <int?>{};
    for (final target in _arguments(body, 'proxy_pass')) {
      final upstream = upstreams[_upstreamName.firstMatch(target)?[1]];
      if (upstream == null || upstream.isEmpty) {
        found.add(_portOf(target));
      } else {
        found.addAll(upstream);
      }
    }
    return found;
  }

  static const _thisMachine = {
    'localhost',
    '127.0.0.1',
    '0.0.0.0',
    '[::1]',
    'host.docker.internal',
  };

  /// Replaces the ports named in [changes] and nothing else. One pass, so
  /// swapped ports do not run into each other. Null when several machines use a
  /// port to be changed (only one of them can be meant), or when it is also used
  /// where it cannot be replaced.
  static String? replacePorts(String content, Map<int, int> changes) {
    final machines = <int, String>{};
    for (final m in _proxyPort.allMatches(content)) {
      final port = int.parse(m[3]!);
      if (!changes.containsKey(port) || changes[port] == port) continue;
      final host = _thisMachine.contains(m[2]) ? 'localhost' : m[2]!;
      if (machines.putIfAbsent(port, () => host) != host) return null;
    }
    final updated = content.replaceAllMapped(_proxyPort, (m) {
      final next = changes[int.parse(m[3]!)];
      return next == null ? m[0]! : '${m[1]}$next';
    });
    return changes.entries
            .any((e) => e.key != e.value && usedElsewhere(content, e.key))
        ? null
        : updated;
  }

  /// Whether [port] is also used where it cannot be replaced: in a variable, a
  /// `map`, quotes or after a comment. Directives that name the port of nginx
  /// itself do not count.
  static bool usedElsewhere(String content, int port) {
    final rest = _withoutComments(
            content.replaceAllMapped(_proxyPort, (m) => m[1]!))
        .replaceAll(_ownPort, '');
    return RegExp(':$port(?!\\d)|\\bset\\s+\\S+\\s+["\']?$port["\']?\\s*;')
        .hasMatch(rest);
  }

  static final _ownPort = RegExp(
      r'\b(?<=(?:^|[;{}])\s*)(?:listen|server_name|return|rewrite|add_header|proxy_set_header)\s[^;]*;');

  /// Points an Odoo conf to the new ports. Null when it is unclear which port
  /// is which.
  static String? withOdooPorts(String content,
      {required int httpPort, required int longpollingPort}) {
    if (_template(content) case final template?) {
      return template(httpPort, longpollingPort);
    }
    final (httpPort: oldHttp, lpPort: oldLp) = odooPorts(content);
    if (oldHttp == null) return null;
    if (_odooTargets(content).lp.isNotEmpty && oldLp == null) return null;
    if (oldLp == null) {
      // Without a longpolling block another port may be anything.
      final others = ports(content).difference({oldHttp, longpollingPort});
      if (others.isNotEmpty) return null;
    } else if (oldLp == oldHttp && httpPort != longpollingPort) {
      return null;
    }
    return replacePorts(content, {
      oldHttp: httpPort,
      if (oldLp != null) oldLp: longpollingPort,
    });
  }

  /// The plain names in `server_name` that end with [suffix] (`.example.test`),
  /// without it. Wildcards and regular expressions are left out.
  static List<String> subdomains(String content, String suffix) => [
        for (final m in RegExp(r'\bserver_name\s+([^;]+);')
            .allMatches(_withoutComments(content)))
          for (final name in m[1]!.trim().split(RegExp(r'\s+')))
            if (name.endsWith(suffix))
              if (name.substring(0, name.length - suffix.length)
                  case final sub when _plainName.hasMatch(sub))
                sub,
      ];

  static final _plainName = RegExp(r'^[A-Za-z0-9_]([A-Za-z0-9_.-]*[A-Za-z0-9_])?$');

  /// Whether [content] is exactly what the app writes, whatever the ports: then
  /// deleting it loses nothing.
  static bool isGenerated(String content) => _template(content) != null;

  /// The template that gives exactly [content], as a function of its ports.
  static String Function(int httpPort, int longpollingPort)? _template(
      String content) {
    final domain = RegExp(r'server_name ([^\s;]+);').firstMatch(content)?[1];
    final (:httpPort, :lpPort) = odooPorts(content);
    if (domain == null || httpPort == null) return null;
    for (final hostNetwork in [true, false]) {
      for (final template in [
        (int http, int lp) => NginxTemplates.odooConf(
            domain: domain,
            httpPort: http,
            longpollingPort: lp,
            useHostNetwork: hostNetwork),
        (int http, int lp) => NginxTemplates.genericConf(
            domain: domain, port: http, useHostNetwork: hostNetwork),
      ]) {
        if (template(httpPort, lpPort ?? httpPort) == content) return template;
      }
    }
    return null;
  }
}
