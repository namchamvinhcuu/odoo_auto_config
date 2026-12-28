// Regression test cho: odoo.conf sinh ra luôn ghi `longpolling_port` — key này
// đã bị bỏ từ Odoo 18 (14-15 chỉ longpolling_port; 16-17 có cả hai, longpolling
// = alias deprecated; 18+ chỉ gevent_port). Nay `OdooTemplates.odooConf` ghi
// `gevent_port` cho version >= 18 và giữ `longpolling_port` cho version < 18.
//
// Thêm: script git-repositories không còn nhúng token — đọc GITHUB_TOKEN từ
// ~/.secrets/github.env.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/templates/odoo_templates.dart';

String _conf(int? version, {int lp = 8072}) => version == null
    ? OdooTemplates.odooConf(
        httpPort: 8069,
        longpollingPort: lp,
        projectPath: '/p',
        filestorePath: '/p/filestore',
      )
    : OdooTemplates.odooConf(
        httpPort: 8069,
        longpollingPort: lp,
        projectPath: '/p',
        filestorePath: '/p/filestore',
        odooVersion: version,
      );

/// Config lines `key = value` (not comments) so `# xmlrpc_port` etc. never count.
Map<String, String> _keys(String conf) {
  final out = <String, String>{};
  for (final line in conf.split('\n')) {
    final m = RegExp(r'^([A-Za-z_]+)\s*=\s*(.*)$').firstMatch(line.trim());
    if (m != null) out[m.group(1)!] = m.group(2)!;
  }
  return out;
}

void main() {
  group('OdooVersions.portKeyFor', () {
    test('boundary: 15 -> longpolling_port, 16 -> gevent_port', () {
      expect(OdooVersions.portKeyFor(15), 'longpolling_port');
      expect(OdooVersions.portKeyFor(16), 'gevent_port');
    });

    test('old + far-future versions', () {
      expect(OdooVersions.portKeyFor(14), 'longpolling_port');
      expect(OdooVersions.portKeyFor(17), 'gevent_port');
      expect(OdooVersions.portKeyFor(18), 'gevent_port');
      expect(OdooVersions.portKeyFor(20), 'gevent_port');
      expect(OdooVersions.portKeyFor(99), 'gevent_port');
    });

    test('cutoff constant is 16', () {
      expect(OdooVersions.geventPortSinceVersion, 16);
    });
  });

  group('OdooTemplates.odooConf port key', () {
    for (final v in [14, 15, 16, 17, 18, 19, 20]) {
      final expected = v >= 16 ? 'gevent_port' : 'longpolling_port';
      final other = v >= 16 ? 'longpolling_port' : 'gevent_port';
      test('Odoo $v writes $expected only, with the port value', () {
        final keys = _keys(_conf(v, lp: 18072));
        expect(keys[expected], '18072');
        expect(keys.containsKey(other), isFalse,
            reason: 'never both keys (Odoo $v)');
        expect(keys['http_port'], '8069');
      });
    }

    test('default odooVersion (17) writes gevent_port', () {
      final keys = _keys(_conf(null));
      expect(keys['gevent_port'], '8072');
      expect(keys.containsKey('longpolling_port'), isFalse);
    });

    test('exactly one port line is written (no duplicate key)', () {
      for (final v in [15, 16, 17, 18]) {
        final n = RegExp(r'^(longpolling_port|gevent_port)\s*=', multiLine: true)
            .allMatches(_conf(v))
            .length;
        expect(n, 1, reason: 'Odoo $v');
      }
    });
  });

  group('OdooTemplates.gitRepositoriesSh (no embedded token)', () {
    test('sources the secrets file and reads GITHUB_TOKEN', () {
      final sh = OdooTemplates.gitRepositoriesSh(org: 'acme');
      expect(
          sh,
          contains(
              r'[ -f "$HOME/.secrets/github.env" ] && source "$HOME/.secrets/github.env"'));
      expect(sh, contains(r'TOKEN="${GITHUB_TOKEN:-}"'));
      expect(sh, contains('ORG_NAME="acme"'));
      expect(sh, isNot(contains('ghp_')));
      expect(sh, isNot(contains('TOKEN="YOUR_GITHUB_TOKEN"')),
          reason: 'placeholder is no longer assigned as TOKEN');
    });

    test('repo listing passes the token via curl stdin config, not argv (-H)',
        () {
      final sh = OdooTemplates.gitRepositoriesSh(org: 'acme');
      expect(sh, contains('curl -sS -K -'));
      expect(sh, contains(r'header = \"Authorization: token $TOKEN\"'));
      expect(sh, isNot(contains('-H "Authorization')));
      expect(sh, isNot(contains("-H 'Authorization")));
    });

    test('empty org falls back to the placeholder', () {
      expect(OdooTemplates.gitRepositoriesSh(),
          contains('ORG_NAME="YOUR_ORGANIZATION"'));
    });

    test('generated script passes `bash -n` syntax check', () async {
      final bash = await Process.run('which', ['bash']);
      if (bash.exitCode != 0) {
        markTestSkipped('bash not installed on this machine');
        return;
      }
      final dir = await Directory.systemTemp.createTemp('gitrepo_sh_test_');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/git-repositories.sh');
      await f.writeAsString(OdooTemplates.gitRepositoriesSh(org: 'acme'));

      final r = await Process.run('bash', ['-n', f.path]);

      expect(r.exitCode, 0, reason: '${r.stderr}');
    });
  });

  group('OdooTemplates.gitRepositoriesPs1 (no embedded token)', () {
    test('reads GITHUB_TOKEN from env and keeps the ORG line', () {
      final ps1 = OdooTemplates.gitRepositoriesPs1(org: 'acme');
      expect(ps1, contains(r'$env:GITHUB_TOKEN'));
      expect(ps1, contains(r'$TOKEN = $env:GITHUB_TOKEN'));
      expect(ps1, contains(r'$ORG_NAME = "acme"'));
      expect(ps1, contains('.secrets'));
      expect(ps1, isNot(contains('ghp_')));
    });

    test('empty org falls back to the placeholder', () {
      expect(OdooTemplates.gitRepositoriesPs1(),
          contains(r'$ORG_NAME = "YOUR_ORGANIZATION"'));
    });
  });
}
