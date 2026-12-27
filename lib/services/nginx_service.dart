import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/models/command_result.dart';
import 'package:odoo_auto_config/models/json_values.dart';
import 'package:odoo_auto_config/templates/nginx_templates.dart';
import 'command_runner.dart';
import 'new_folder.dart';
import 'nginx_conf.dart';
import 'platform_service.dart';
import 'storage_service.dart';

/// [warning] says what was not fully applied. [shared]: nothing was touched,
/// because another entry uses the conf. [keptAs]: the new name of a conf that
/// held more than the app writes itself.
typedef NginxRemoval = ({
  String domain,
  String? warning,
  bool shared,
  String? keptAs
});

/// It is unclear which port to replace in [fileName], which was not changed.
class NginxPortsUnclearException implements Exception {
  final String fileName;
  final Set<int> found;

  /// The ports the project has now.
  final String wanted;

  const NginxPortsUnclearException(this.fileName, this.found,
      {required this.wanted});

  @override
  String toString() => '$fileName: cannot tell which port to replace '
      '(found: ${found.isEmpty ? 'none' : found.join(', ')})';
}

class NginxService {
  // ── Init project structure ──

  static Future<bool> isMkcertAvailable() async {
    try {
      final mkcert = await PlatformService.mkcertPath;
      final result = await runCommand(mkcert, ['-version']);
      return result.isSuccess;
    } catch (_) {
      return false;
    }
  }

  static ({String executable, List<String> args, String description})
      mkcertInstallCommand() {
    if (Platform.isWindows) {
      return (
        executable: 'winget',
        args: [
          'install',
          'FiloSottile.mkcert',
          '--accept-package-agreements',
          '--accept-source-agreements',
        ],
        description: 'winget install FiloSottile.mkcert',
      );
    } else if (Platform.isMacOS) {
      return (
        executable: 'brew',
        args: ['install', 'mkcert'],
        description: 'brew install mkcert',
      );
    } else if (PlatformService.isDnf) {
      return (
        executable: 'pkexec',
        args: ['dnf', 'install', '-y', 'mkcert'],
        description: 'pkexec dnf install -y mkcert',
      );
    } else {
      return (
        executable: 'pkexec',
        args: ['apt', 'install', '-y', 'mkcert'],
        description: 'pkexec apt install -y mkcert',
      );
    }
  }

  static Future<int> installMkcert(void Function(String line) onOutput) async {
    final cmd = mkcertInstallCommand();
    onOutput('[+] Running: ${cmd.description}');
    onOutput('');

    try {
      final process = await Process.start(
        cmd.executable,
        cmd.args,
        runInShell: true,
      );

      String lastLine = '';
      final stdoutDone = process.stdout
          .transform(utf8.decoder)
          .listen((data) {
        for (final line in data.split('\n')) {
          final cleaned = CommandRunner.cleanLine(line);
          if (cleaned == null) continue;
          if (cleaned == CommandRunner.spinnerPlaceholder && lastLine == cleaned) continue;
          lastLine = cleaned;
          onOutput(cleaned);
        }
      }).asFuture();

      final stderrDone = process.stderr
          .transform(utf8.decoder)
          .listen((data) {
        for (final line in data.split('\n')) {
          final cleaned = CommandRunner.cleanLine(line);
          if (cleaned == null) continue;
          if (cleaned == CommandRunner.spinnerPlaceholder && lastLine == cleaned) continue;
          lastLine = cleaned;
          onOutput('[WARN] $cleaned');
        }
      }).asFuture();

      await Future.wait([stdoutDone, stderrDone]);
      final exitCode = await process.exitCode;

      if (exitCode == 0) {
        onOutput('');
        onOutput('[+] mkcert installed successfully!');
        // Install CA
        onOutput('[+] Installing local CA...');
        final mkcert = await PlatformService.mkcertPath;
        await CommandRunner.run(mkcert, ['-install']);
        onOutput('[+] Done!');
      } else {
        onOutput('');
        onOutput('[ERROR] Installation failed with exit code $exitCode');
      }

      return exitCode;
    } catch (e) {
      onOutput('[ERROR] $e');
      return -1;
    }
  }

  static Future<String> initProject({
    required String baseDir,
    required String folderName,
    required String domain,
    required void Function(String line) onOutput,
  }) async {
    final projectDir = p.join(baseDir, folderName);
    final folder = await NewFolder.claim(projectDir);
    try {
      await _writeProject(
        projectDir: projectDir,
        folderName: folderName,
        domain: domain,
        onOutput: onOutput,
      );
    } catch (_) {
      // Without this a retry would be refused.
      try {
        await folder.undo();
      } catch (e) {
        onOutput('[WARN] Could not remove $projectDir: $e');
      }
      rethrow;
    }
    return projectDir;
  }

  static Future<void> _writeProject({
    required String projectDir,
    required String folderName,
    required String domain,
    required void Function(String line) onOutput,
  }) async {
    final confDir = p.join(projectDir, 'conf.d');
    final certsDir = p.join(projectDir, 'certs');

    // Create directories
    onOutput('[+] Creating directories...');
    await Directory(confDir).create(recursive: true);
    await Directory(certsDir).create(recursive: true);
    onOutput('[+] Created: $confDir');
    onOutput('[+] Created: $certsDir');

    // Strip leading dot from domain if present
    final cleanDomain = domain.startsWith('.') ? domain.substring(1) : domain;

    // Install mkcert CA first (required before generating certs)
    final mkcert = await PlatformService.mkcertPath;
    onOutput('');
    onOutput('[+] Installing mkcert local CA...');
    final caResult = await runCommand(mkcert, ['-install']);
    if (caResult.exitCode != 0) {
      onOutput('[WARN] mkcert CA install: ${caResult.stderr}');
    } else {
      onOutput('[+] Local CA installed');
    }

    // Generate SSL certs with mkcert
    onOutput('');
    onOutput('[+] Generating SSL certificates with mkcert...');
    final certName = '$cleanDomain+4';
    final mkcertResult = await runCommand(mkcert, [
      '-cert-file',
      p.join(certsDir, '$certName.pem'),
      '-key-file',
      p.join(certsDir, '$certName-key.pem'),
      cleanDomain,
      '*.$cleanDomain',
      'localhost',
      '127.0.0.1',
      '::1',
    ]);
    if (mkcertResult.exitCode != 0) {
      onOutput('[ERROR] mkcert failed: ${mkcertResult.stderr}');
      throw Exception('mkcert failed: ${mkcertResult.stderr}');
    }
    onOutput('[+] SSL certificates generated');

    // Linux/macOS use host network; Windows uses port mapping + host.docker.internal
    final useHostNetwork = !Platform.isWindows;

    // Write nginx.conf
    onOutput('');
    onOutput('[+] Writing nginx.conf...');
    final nginxConf = NginxTemplates.nginxConf(
      certFile: '/etc/nginx/certs/$certName.pem',
      certKeyFile: '/etc/nginx/certs/$certName-key.pem',
    );
    await File(p.join(projectDir, 'nginx.conf')).writeAsString(nginxConf);

    // Write docker-compose.yml
    onOutput('[+] Writing docker-compose.yml...');
    final dockerCompose =
        NginxTemplates.dockerCompose(useHostNetwork: useHostNetwork);
    await File(p.join(projectDir, 'docker-compose.yml'))
        .writeAsString(dockerCompose);

    // Write .gitignore
    await File(p.join(projectDir, '.gitignore'))
        .writeAsString('certs/\n');

    onOutput('');
    onOutput('[+] Nginx project created at: $projectDir');
    onOutput('[+] Next: cd $folderName && docker compose up -d');
  }

  /// The folder that holds [confDir] and the rest of the nginx project.
  static String projectRoot(String confDir) =>
      p.basename(confDir) == 'conf.d' ? p.dirname(confDir) : confDir;

  /// Deletes the nginx project at [root], if it is still there. Returns false,
  /// with nothing deleted, when [root] does not look like one.
  static Future<bool> deleteProject(String root) async {
    if (root.isEmpty) return false;
    // With a trailing separator a link is followed when it is deleted.
    final dir = Directory(p.normalize(root));
    if (!await dir.exists()) return true;
    if (!await File(p.join(dir.path, 'nginx.conf')).exists() ||
        !await Directory(p.join(dir.path, 'conf.d')).exists()) {
      return false;
    }
    // The two proofs go last, so a delete that failed halfway can be repeated.
    if (!await FileSystemEntity.isLink(dir.path)) {
      await for (final entity in dir.list(followLinks: false)) {
        if (!const {'nginx.conf', 'conf.d'}
            .contains(p.basename(entity.path))) {
          await entity.delete(recursive: true);
        }
      }
      await Directory(p.join(dir.path, 'conf.d')).delete(recursive: true);
    }
    await dir.delete(recursive: true);
    return true;
  }

  // ── Port check ──

  /// Check if a port is in use and return info about the process
  static Future<({bool inUse, String? process, int? pid})> checkPort(
      int port) async {
    try {
      if (Platform.isWindows) {
        final result = await Process.run(
            'netstat', ['-ano', '-p', 'TCP'], runInShell: true);
        if (result.exitCode == 0) {
          for (final line in result.stdout.toString().split('\n')) {
            if (line.contains(':$port ') && line.contains('LISTENING')) {
              final parts = line.trim().split(RegExp(r'\s+'));
              final pid = int.tryParse(parts.last);
              String? processName;
              if (pid != null) {
                final taskResult = await Process.run(
                    'tasklist', ['/FI', 'PID eq $pid', '/FO', 'CSV'],
                    runInShell: true);
                if (taskResult.exitCode == 0) {
                  final lines = taskResult.stdout.toString().split('\n');
                  if (lines.length > 1) {
                    processName = lines[1].split(',').first.replaceAll('"', '');
                  }
                }
              }
              return (inUse: true, process: processName, pid: pid);
            }
          }
        }
      } else {
        // macOS / Linux
        // -iTCP, not -i: -sTCP:LISTEN does not filter UDP, so an outgoing
        // QUIC socket to a remote :443 would be reported as a conflict.
        final result = await Process.run(
            'lsof', ['-iTCP:$port', '-sTCP:LISTEN', '-t'],
            runInShell: true);
        if (result.exitCode == 0 && result.stdout.toString().trim().isNotEmpty) {
          final pid =
              int.tryParse(result.stdout.toString().trim().split('\n').first);
          String? processName;
          if (pid != null) {
            final psResult = await Process.run(
                'ps', ['-p', '$pid', '-o', 'comm='], runInShell: true);
            if (psResult.exitCode == 0) {
              processName = psResult.stdout.toString().trim();
            }
          }
          return (inUse: true, process: processName, pid: pid);
        }
      }
    } catch (_) {}
    return (inUse: false, process: null, pid: null);
  }

  /// Check if a docker container is running with host network
  static Future<bool> isDockerContainerRunning(String containerName) async {
    try {
      final docker = await PlatformService.dockerPath;
      final result = await Process.run(
          docker,
          ['inspect', '--format', '{{.State.Running}}', containerName],
          runInShell: true);
      return result.exitCode == 0 &&
          result.stdout.toString().trim() == 'true';
    } catch (_) {
      return false;
    }
  }

  /// Check both port 80 and 443, return list of conflicts with source detection
  static Future<
      ({
        List<({int port, String? process, int? pid, String source})> conflicts,
        bool dockerNginxRunning,
      })> checkNginxPorts(String containerName) async {
    final dockerRunning = await isDockerContainerRunning(containerName);

    final conflicts =
        <({int port, String? process, int? pid, String source})>[];
    for (final port in [80, 443]) {
      final result = await checkPort(port);
      if (result.inUse) {
        // Determine source: if docker nginx is running and process is docker runtime
        final processName = (result.process ?? '').toLowerCase();
        final isDocker = dockerRunning &&
            (processName.contains('docker') ||
                processName.contains('orbstack') ||
                processName.contains('com.docker') ||
                processName.contains('vpnkit') ||
                processName.contains('containerd'));

        conflicts.add((
          port: port,
          process: result.process,
          pid: result.pid,
          source: isDocker ? 'docker:$containerName' : 'local',
        ));
      }
    }
    return (conflicts: conflicts, dockerNginxRunning: dockerRunning);
  }

  /// Kill a process by PID (elevated on macOS/Linux)
  static Future<CommandResult> killProcess(int pid) async {
    if (Platform.isWindows) {
      return CommandRunner.run('taskkill', ['/F', '/PID', '$pid']);
    } else if (Platform.isMacOS) {
      return CommandRunner.run('osascript', [
        '-e',
        'do shell script "kill -9 $pid" with administrator privileges',
      ]);
    } else {
      return CommandRunner.run('pkexec', ['kill', '-9', '$pid']);
    }
  }

  /// Check if a process name looks like local nginx
  static bool isLocalNginx(String? processName) {
    if (processName == null) return false;
    final lower = processName.toLowerCase();
    return lower.contains('nginx') &&
        !lower.contains('docker') &&
        !lower.contains('orbstack') &&
        !lower.contains('containerd');
  }

  // ── Settings ──

  static Future<Map<String, dynamic>> loadSettings() async {
    final settings = await StorageService.loadSettings();
    return _nginxOf(settings);
  }

  /// Saves only the keys in [changes]; the others may have been changed by
  /// another window.
  static Future<void> saveSettings(Map<String, dynamic> changes) async {
    await StorageService.updateSettings((settings) {
      settings['nginx'] = {..._nginxOf(settings), ...changes};
    });
  }

  static Map<String, dynamic> _nginxOf(Map<String, dynamic> settings) {
    final saved = settings['nginx'];
    return saved is Map<String, dynamic> ? saved : {};
  }

  /// Ensure domain suffix starts with a dot
  static String _ensureDot(String suffix) =>
      suffix.startsWith('.') ? suffix : '.$suffix';

  // ── Domain & file helpers ──

  static String getDomain(String projectName, String domainSuffix) {
    final sanitized = projectName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\-]'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
    return '$sanitized$domainSuffix';
  }

  static String getConfFileName(String projectName) {
    final sanitized = projectName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return '$sanitized.conf';
  }

  /// Parse http and longpolling ports from an Odoo nginx conf file
  static Future<({int? httpPort, int? lpPort})> parseOdooPorts(
      String confDir, String subdomain, String domainSuffix) async {
    final file = await findConf(confDir, subdomain, domainSuffix);
    if (file == null) return (httpPort: null, lpPort: null);
    return NginxConf.odooPorts(await file.readAsString());
  }

  // ── Check status ──

  /// The conf of [subdomain], or null. The app itself writes `my-app` to
  /// `my_app.conf`; a hand-written one may be named exactly after it. When both
  /// exist, the one that serves the subdomain counts.
  static Future<File?> findConf(
      String confDir, String subdomain, String domainSuffix) async {
    final found = <File>[];
    for (final name in {getConfFileName(subdomain), '$subdomain.conf'}) {
      if (p.basename(name) != name) continue;
      final file = File(p.join(confDir, name));
      if (await file.exists()) found.add(file);
    }
    if (found.length > 1 &&
        !(await _served(found.first, domainSuffix)).contains(subdomain) &&
        (await _served(found.last, domainSuffix)).contains(subdomain)) {
      return found.last;
    }
    return found.firstOrNull;
  }

  /// The subdomains that [conf] serves; none when it cannot be read.
  static Future<List<String>> _served(File conf, String domainSuffix) async {
    try {
      final content = await conf
          .readAsString(encoding: const Utf8Codec(allowMalformed: true));
      return NginxConf.subdomains(content, _ensureDot(domainSuffix));
    } catch (e) {
      debugPrint('[NginxService] cannot read ${conf.path}: $e');
      return const [];
    }
  }

  /// The subdomain that [conf] really serves for a link to [subdomain]: older
  /// links hold the file name, `my_app` for `my-app.example.test`.
  static Future<String> _realSubdomain(
      File? conf, String subdomain, String domainSuffix) async {
    if (conf == null) return subdomain;
    final served = await _served(conf, domainSuffix);
    return served.isEmpty || served.contains(subdomain)
        ? subdomain
        : served.first;
  }

  /// The domain under which a project linked to [subdomain] can be opened.
  static Future<String> siteDomain(String subdomain) async {
    final nginx = await loadSettings();
    final suffix = _ensureDot((nginx['domainSuffix'] ?? '').toString());
    final confDir = (nginx['confDir'] ?? '').toString();
    try {
      if (confDir.isNotEmpty) {
        final conf = await findConf(confDir, subdomain, suffix);
        return '${await _realSubdomain(conf, subdomain, suffix)}$suffix';
      }
    } catch (e) {
      // `exists` throws in a folder that cannot be entered.
      debugPrint('[NginxService] cannot look for the conf of $subdomain: $e');
    }
    return '$subdomain$suffix';
  }

  static Stream<File> _confs(String confDir) async* {
    final dir = Directory(confDir);
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.conf')) yield entity;
    }
  }

  /// The subdomain of every conf in [confDir]: the one it serves when that leads
  /// back to the same file, else its file name.
  static Future<Set<String>> getExistingSubdomains(
      String confDir, String domainSuffix) async {
    final result = <String>{};
    await for (final conf in _confs(confDir)) {
      var subdomain = p.basenameWithoutExtension(conf.path);
      for (final served in await _served(conf, domainSuffix)) {
        final found = await findConf(confDir, served, domainSuffix);
        if (found != null && _sameFile(found, conf)) {
          subdomain = served;
          break;
        }
      }
      result.add(subdomain);
    }
    return result;
  }

  // macOS and Windows ignore case. Elsewhere two confs that differ only in case
  // count as one, which at worst keeps a conf that could have been removed.
  static bool _sameFile(File a, File b) =>
      p.basename(a.path).toLowerCase() == p.basename(b.path).toLowerCase();

  /// Get all ports currently proxied by nginx (from both Odoo + Other projects)
  static Future<Map<int, String>> getUsedPorts() async {
    final usedPorts = <int, String>{};

    // Odoo projects: httpPort + longpollingPort for projects with nginx active
    final nginx = await loadSettings();
    final confDir = (nginx['confDir'] ?? '').toString();
    if (confDir.isEmpty) return usedPorts;
    final suffix = (nginx['domainSuffix'] ?? '').toString();

    Future<bool> served(Map<String, dynamic> entry) async {
      final subdomain = _subdomainOf(entry);
      return subdomain.isNotEmpty &&
          await findConf(confDir, subdomain, suffix) != null;
    }

    final projects = await StorageService.loadProjects();
    for (final p in projects) {
      final name = (p['name'] ?? '').toString();
      if (await served(p)) {
        final http = intOf(p['httpPort']) ?? 0;
        final lp = intOf(p['longpollingPort']) ?? 0;
        if (http > 0) usedPorts[http] = name;
        if (lp > 0) usedPorts[lp] = name;
      }
    }

    // Other projects: port for workspaces with nginx active
    final workspaces = await StorageService.loadWorkspaces();
    for (final w in workspaces) {
      final name = (w['name'] ?? '').toString();
      if (await served(w)) {
        final port = intOf(w['port']) ?? 0;
        if (port > 0) usedPorts[port] = name;
      }
    }

    return usedPorts;
  }

  static String _subdomainOf(Map<String, dynamic> entry) =>
      (entry['nginxSubdomain'] ?? '').toString();

  /// Whether more than one project or workspace is linked to the conf of
  /// [subdomain]; the one being removed is still listed.
  static Future<bool> _isShared(String confDir, String subdomain,
      String domainSuffix, File? conf) async {
    var users = 0;
    for (final entry in [
      ...await StorageService.loadProjects(),
      ...await StorageService.loadWorkspaces(),
    ]) {
      final other = _subdomainOf(entry);
      if (other.isEmpty) continue;
      if (other == subdomain) {
        users++;
      } else if (conf != null) {
        final otherConf = await findConf(confDir, other, domainSuffix);
        if (otherConf != null && _sameFile(otherConf, conf)) users++;
      }
    }
    return users > 1;
  }

  /// Sanitize project name to a valid subdomain
  static String sanitizeSubdomain(String name) {
    return name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\-]'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
  }

  // ── Setup ──

  /// Test-only seam: the hosts edit needs admin rights, the reload a real
  /// container, and mkcert changes the trust store.
  @visibleForTesting
  static Future<CommandResult> Function(String executable, List<String> args)
      runCommand = CommandRunner.run;

  /// Throws when the conf cannot be written. When the conf is written but the
  /// hosts edit or the nginx reload fails, [warning] says what failed: the conf
  /// is already in place, so callers must still save the project's subdomain.
  static Future<({String domain, String? warning})> setupOdoo({
    required String subdomain,
    required int httpPort,
    required int longpollingPort,
  }) async {
    final nginx = await loadSettings();
    _validateSettings(nginx);

    final confDir = nginx['confDir'] as String;
    final suffix = nginx['domainSuffix'] as String;
    final container = nginx['containerName'] as String;
    final domain = '$subdomain${_ensureDot(suffix)}';

    final content = NginxTemplates.odooConf(
      domain: domain,
      httpPort: httpPort,
      longpollingPort: longpollingPort,
      useHostNetwork: !Platform.isWindows,
    );

    await _writeNewConf(confDir, subdomain, suffix, content);
    final hosts = await _editHosts(domain, add: true);
    final reload = await _reloadNginx(container);

    return (domain: domain, warning: _failureWarning(domain, hosts, reload));
  }

  /// See [setupOdoo] for the meaning of [warning].
  static Future<({String domain, String? warning})> setupGeneric({
    required String subdomain,
    required int port,
  }) async {
    final nginx = await loadSettings();
    _validateSettings(nginx);

    final confDir = nginx['confDir'] as String;
    final suffix = nginx['domainSuffix'] as String;
    final container = nginx['containerName'] as String;
    final domain = '$subdomain${_ensureDot(suffix)}';

    final content = NginxTemplates.genericConf(
      domain: domain,
      port: port,
      useHostNetwork: !Platform.isWindows,
    );

    await _writeNewConf(confDir, subdomain, suffix, content);
    final hosts = await _editHosts(domain, add: true);
    final reload = await _reloadNginx(container);

    return (domain: domain, warning: _failureWarning(domain, hosts, reload));
  }

  /// Like [updateGenericPort], for both ports of an Odoo conf. Writes a new conf
  /// when there is none.
  static Future<String?> updateOdooPorts({
    required String subdomain,
    required int httpPort,
    required int longpollingPort,
  }) async {
    final nginx = await loadSettings();
    _validateSettings(nginx);

    final file = await findConf(nginx['confDir'] as String, subdomain,
        nginx['domainSuffix'] as String);
    if (file == null) {
      final result = await setupOdoo(
        subdomain: subdomain,
        httpPort: httpPort,
        longpollingPort: longpollingPort,
      );
      return result.warning;
    }
    final fileName = p.basename(file.path);
    final content = await file.readAsString();
    final updated = NginxConf.withOdooPorts(content,
        httpPort: httpPort, longpollingPort: longpollingPort);
    if (updated == null) {
      throw NginxPortsUnclearException(fileName, NginxConf.ports(content),
          wanted: 'HTTP $httpPort, longpolling $longpollingPort');
    }
    if (updated != content) await file.writeAsString(updated);

    final reload = await _reloadNginx(nginx['containerName'] as String);
    return _failureWarning(fileName, null, reload);
  }

  /// Points an existing conf to [newPort] by editing only the port, because a
  /// linked conf may be hand-written. Returns a warning like [setupOdoo], and
  /// throws without changing anything when it is unclear which port to replace.
  static Future<String?> updateGenericPort({
    required String subdomain,
    required int? oldPort,
    required int newPort,
  }) async {
    final nginx = await loadSettings();
    _validateSettings(nginx);

    final confDir = nginx['confDir'] as String;
    final file = await findConf(
            confDir, subdomain, nginx['domainSuffix'] as String) ??
        File(p.join(confDir, getConfFileName(subdomain)));
    final fileName = p.basename(file.path);
    final content = await file.readAsString();
    final ports = NginxConf.ports(content);
    // In a hand-written conf another port may belong to anything.
    final target = ports.contains(oldPort)
        ? oldPort
        : ports.length == 1 && NginxConf.isGenerated(content)
            ? ports.single
            : null;
    final updated = target == null
        ? null
        : NginxConf.replacePorts(content, {target: newPort});
    if (updated == null) {
      throw NginxPortsUnclearException(fileName, ports, wanted: '$newPort');
    }
    await file.writeAsString(updated);

    final reload = await _reloadNginx(nginx['containerName'] as String);
    return _failureWarning(fileName, null, reload);
  }

  // ── Remove ──

  /// Takes the site of [subdomain] down, unless another project or workspace
  /// uses the same conf. Call it while the entry being removed is still listed.
  static Future<NginxRemoval> removeNginx(String subdomain) async {
    final nginx = await loadSettings();
    _validateSettings(nginx);

    final confDir = nginx['confDir'] as String;
    final suffix = _ensureDot(nginx['domainSuffix'] as String);
    final container = nginx['containerName'] as String;

    final conf = await findConf(confDir, subdomain, suffix);
    final real = await _realSubdomain(conf, subdomain, suffix);
    final domain = '$real$suffix';
    if (await _isShared(confDir, subdomain, suffix, conf)) {
      debugPrint('[NginxService] $domain stays: another entry uses its conf');
      return (domain: domain, warning: null, shared: true, keptAs: null);
    }

    // Before anything is changed: the folder may not be readable.
    var servedElsewhere = false;
    await for (final other in _confs(confDir)) {
      if (conf != null && _sameFile(other, conf)) continue;
      if ((await _served(other, suffix)).contains(real)) servedElsewhere = true;
    }

    String? keptAs;
    if (conf != null) {
      // A conf the app cannot read is not one it wrote.
      final content = await conf
          .readAsString(encoding: const Utf8Codec(allowMalformed: true));
      if (NginxConf.isGenerated(content)) {
        await conf.delete();
      } else {
        // nginx only includes `*.conf`.
        final time = DateTime.now().toIso8601String().replaceAll(':', '-');
        final kept = '${conf.path}.removed-$time';
        await conf.rename(kept);
        keptAs = p.basename(kept);
        debugPrint('[NginxService] hand-edited conf kept as $kept');
      }
    }
    final hosts =
        servedElsewhere ? null : await _editHosts(domain, add: false);
    final reload = await _reloadNginx(container);

    return (
      domain: domain,
      warning: _failureWarning(domain, hosts, reload,
          conf: conf == null
              ? '${getConfFileName(subdomain)} not found in $confDir'
              : null),
      shared: false,
      keptAs: keptAs,
    );
  }

  // ── Private helpers ──

  static String? _failureWarning(
      String domain, CommandResult? hosts, CommandResult reload,
      {String? conf}) {
    String detail(CommandResult r) =>
        r.stderr.isNotEmpty ? r.stderr : 'exit code ${r.exitCode}';
    final failures = [
      if (conf != null) 'conf: $conf',
      if (hosts != null && !hosts.isSuccess) 'hosts: ${detail(hosts)}',
      if (!reload.isSuccess) 'nginx reload: ${detail(reload)}',
    ];
    if (failures.isEmpty) return null;
    final warning = failures.join('\n');
    debugPrint('[NginxService] $domain not fully applied: $warning');
    return warning;
  }

  static void _validateSettings(Map<String, dynamic> nginx) {
    if (nginx['confDir'] == null ||
        nginx['domainSuffix'] == null ||
        nginx['containerName'] == null ||
        (nginx['confDir'] as String).isEmpty ||
        (nginx['domainSuffix'] as String)
            .replaceAll('.', '')
            .trim()
            .isEmpty) {
      throw Exception('Nginx settings not configured');
    }
  }

  /// Refuses a conf that is there by now: the list the user chose from may be
  /// minutes old.
  static Future<void> _writeNewConf(String confDir, String subdomain,
      String domainSuffix, String content) async {
    final existing = await findConf(confDir, subdomain, domainSuffix);
    if (existing != null) {
      throw Exception('${existing.path} already exists');
    }
    await File(p.join(confDir, getConfFileName(subdomain)))
        .writeAsString(content);
  }

  static Future<CommandResult> _reloadNginx(String containerName) async {
    final docker = await PlatformService.dockerPath;
    return runCommand(
        docker, ['exec', containerName, 'nginx', '-s', 'reload']);
  }

  static String get _hostsPath {
    if (Platform.isWindows) {
      return r'C:\Windows\System32\drivers\etc\hosts';
    }
    return '/etc/hosts';
  }

  /// Whether a non-comment hosts line maps exactly [domain].
  static Future<bool> _hostsMaps(String domain) async {
    // A Windows hosts file may be saved in an ANSI code page.
    final content = await File(_hostsPath)
        .readAsString(encoding: const Utf8Codec(allowMalformed: true));
    return LineSplitter.split(content).any((line) => line
        .split('#')
        .first
        .trim()
        .split(RegExp(r'\s+'))
        .skip(1)
        .contains(domain));
  }

  /// Null when there was nothing to change. Never throws: the nginx conf is
  /// already changed by now, so a failure here must end up as a warning.
  static Future<CommandResult?> _editHosts(String domain,
      {required bool add}) async {
    try {
      if (await _hostsMaps(domain) == add) return null;
      final result =
          await (add ? _addHostsEntry(domain) : _removeHostsEntry(domain));
      if (!result.isSuccess || await _hostsMaps(domain) == add) return result;
      // Start-Process does not pass on the elevated child's exit code, and the
      // removal keeps lines that also name other hosts.
      return CommandResult(
        exitCode: -1,
        stdout: '',
        stderr: add
            ? '$_hostsPath still has no entry for $domain'
            : '$_hostsPath still has an entry for $domain',
      );
    } catch (e) {
      return CommandResult(exitCode: -1, stdout: '', stderr: e.toString());
    }
  }

  static Future<CommandResult> _addHostsEntry(String domain) async {
    final entry = '127.0.0.1\t$domain';
    // Without a trailing newline the entry would be glued to the last line.
    final append =
        'if [ \$(tail -c1 /etc/hosts | wc -l) -eq 0 ]; then echo >> /etc/hosts; fi; '
        'echo \'$entry\' >> /etc/hosts';

    if (Platform.isMacOS) {
      return runCommand('osascript', [
        '-e',
        'do shell script "$append" with administrator privileges',
      ]);
    } else if (Platform.isLinux) {
      return runCommand('pkexec', ['bash', '-c', append]);
    } else {
      final tempDir = Platform.environment['TEMP'] ?? r'C:\Windows\Temp';
      final script = File(p.join(tempDir, 'odoo_hosts_add.ps1'));
      const hp = r'C:\Windows\System32\drivers\etc\hosts';
      await script.writeAsString(
        '\$ErrorActionPreference = "Stop"\n'
        '\$raw = [IO.File]::ReadAllText("$hp")\n'
        '\$nl = if (\$raw -and -not \$raw.EndsWith("`n")) { "`r`n" } else { "" }\n'
        'Add-Content -Path "$hp" -Value (\$nl + "$entry") -Encoding UTF8',
      );
      try {
        return await runCommand('powershell', [
          '-Command',
          'Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "${script.path}"',
        ]);
      } finally {
        try { await script.delete(); } catch (_) {}
      }
    }
  }

  static Future<CommandResult> _removeHostsEntry(String domain) async {
    // Only lines whose single hostname is [domain]. `[.]` instead of `\.` keeps
    // the pattern free of backslashes, which AppleScript would unescape.
    // LC_ALL=C: in a UTF-8 locale sed stops at bytes that are not UTF-8.
    final host = domain.replaceAll('.', '[.]');
    final sedScript =
        '/^[[:space:]]*[^#[:space:]]+[[:space:]]+$host[[:space:]]*(#.*)?\$/d';
    if (Platform.isMacOS) {
      return runCommand('osascript', [
        '-e',
        'do shell script "LC_ALL=C sed -i \'\' -E \'$sedScript\' /etc/hosts" with administrator privileges',
      ]);
    } else if (Platform.isLinux) {
      return runCommand('pkexec', [
        'bash',
        '-c',
        'LC_ALL=C sed -i -E \'$sedScript\' /etc/hosts',
      ]);
    } else {
      final tempDir = Platform.environment['TEMP'] ?? r'C:\Windows\Temp';
      final script = File(p.join(tempDir, 'odoo_hosts_remove.ps1'));
      const hp = r'C:\Windows\System32\drivers\etc\hosts';
      await script.writeAsString(
        '\$ErrorActionPreference = "Stop"\n'
        '(Get-Content "$hp") | Where-Object { \$_ -notmatch \'^\\s*[^#\\s]+\\s+$host\\s*(#.*)?\$\' } | Set-Content "$hp" -Encoding UTF8',
      );
      try {
        return await runCommand('powershell', [
          '-Command',
          'Start-Process powershell -Verb RunAs -Wait -ArgumentList "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "${script.path}"',
        ]);
      } finally {
        try { await script.delete(); } catch (_) {}
      }
    }
  }
}
