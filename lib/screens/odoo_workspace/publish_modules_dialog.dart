import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/git_process.dart';
import 'package:odoo_auto_config/services/github_api.dart';
import 'package:odoo_auto_config/services/module_publish_service.dart';
import 'package:odoo_auto_config/services/git_token_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

// ── Publish Modules Dialog ──

/// .gitignore template for Odoo modules
const _odooGitignore = r'''# Byte-compiled / optimized / DLL files
models/__pycache__/
*.py[cod]
*$py.class

# C extensions
*.so

# Distribution / packaging
.Python
build/
develop-eggs/
dist/
downloads/
eggs/
.eggs/
parts/
sdist/
var/
wheels/
*.egg-info/
.installed.cfg
*.egg

# PyInstaller
*.manifest
*.spec

# Installer logs
pip-log.txt
pip-delete-this-directory.txt

# Unit test / coverage reports
htmlcov/
.tox/
.coverage
.coverage.*
.cache
nosetests.xml
coverage.xml
*.cover
.hypothesis/
.pytest_cache/

# Translations
*.mo
*.pot

# Django stuff:
*.log
local_settings.py
db.sqlite3

# Flask stuff:
instance/
.webassets-cache

# Scrapy stuff:
.scrapy

# Sphinx documentation
docs/_build/

# PyBuilder
target/

# Jupyter Notebook
.ipynb_checkpoints

# pyenv
.python-version

# celery beat schedule file
celerybeat-schedule

# SageMath parsed files
*.sage.py

# Environments
.env
.venv
env/
venv/
ENV/
env.bak/
venv.bak/

# Spyder project settings
.spyderproject
.spyproject

# Rope project settings
.ropeproject

# mkdocs documentation
/site

# mypy
.mypy_cache/

# sphinx build directories
_build/

# dotfiles
.*
!.gitignore
!.github
!.mailmap
# compiled python files
*.py[co]
__pycache__/
# setup.py egg_info
*.egg-info
# emacs backup files
*~
# hg stuff
*.orig
status
# odoo filestore
odoo/filestore
# maintenance migration scripts
odoo/addons/base/maintenance

# generated for windows installer?
install/win32/*.bat
install/win32/meta.py

# needed only when building for win32
setup/win32/static/less/
setup/win32/static/wkhtmltopdf/
setup/win32/static/postgresql*.exe

# js tooling
node_modules
jsconfig.json
tsconfig.json
package-lock.json
package.json
.husky

# various virtualenv
/bin/
/build/
/dist/
/include/
/man/
/share/
/src/
*.pyc
''';

class PublishModulesDialog extends StatefulWidget {
  final String projectPath;

  const PublishModulesDialog({
    super.key,
    required this.projectPath,
  });

  @override
  State<PublishModulesDialog> createState() => _PublishModulesDialogState();
}

class _PublishModulesDialogState extends State<PublishModulesDialog> {
  List<String> _modules = [];

  /// Modules whose last publish did not get through.
  Set<String> _unfinished = {};
  final Set<String> _selected = {};
  bool _scanning = true;
  bool _publishing = false;
  final List<TextSpan> _logSpans = [];
  String? _error;

  // Git config
  String _gitOrg = '';
  String _gitToken = '';

  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _scanning = true;
      _error = null;
    });

    try {
      // Read git-org from script file
      final shPath = p.join(widget.projectPath, 'git-repositories.sh');
      final ps1Path = p.join(widget.projectPath, 'git-repositories.ps1');
      final scriptFile = await File(shPath).exists()
          ? File(shPath)
          : (await File(ps1Path).exists() ? File(ps1Path) : null);

      if (scriptFile != null) {
        final content = await scriptFile.readAsString();
        final orgMatch =
            RegExp(r'ORG_NAME\s*=\s*"([^"]*)"').firstMatch(content);
        _gitOrg = orgMatch?.group(1) ?? '';
      }

      // Token: script literal / ~/.secrets/github.env, else default git account
      if (scriptFile != null) {
        final content = await scriptFile.readAsString();
        // Literal token (old scripts) or GITHUB_TOKEN from ~/.secrets/github.env.
        _gitToken = await GitTokenService.resolveScriptToken(content) ?? '';
      }
      if (_gitToken.isEmpty) {
        // Fallback: use default account token
        _gitToken = await StorageService.getDefaultGitToken() ?? '';
      }

      if (!mounted) return;
      // Validate
      if (_gitOrg.isEmpty ||
          _gitOrg == 'YOUR_ORGANIZATION') {
        setState(() {
          _scanning = false;
          _error = context.l10n.publishModulesNoOrg;
        });
        return;
      }
      if (_gitToken.isEmpty ||
          _gitToken == 'YOUR_GITHUB_TOKEN') {
        setState(() {
          _scanning = false;
          _error = context.l10n.publishModulesNoToken;
        });
        return;
      }

      // Scan addons/ for dirs WITHOUT .git, or with an unfinished publish
      final addonsDir =
          Directory(p.join(widget.projectPath, 'addons'));
      final modules = <String>[];
      final unfinished = <String>{};
      if (await addonsDir.exists()) {
        await for (final entity in addonsDir.list()) {
          if (entity is Directory) {
            final name = p.basename(entity.path);
            if (name.startsWith('.')) continue;
            try {
              final state = await ModulePublishService.stateOf(
                entity.path,
                _remoteUrl(name),
              );
              if (state != ModuleGitState.other) modules.add(name);
              if (state == ModuleGitState.unfinished) unfinished.add(name);
            } on FileSystemException catch (e) {
              // One folder the user cannot enter must not hide the rest.
              debugPrint('[PublishModules] skipped ${entity.path}: $e');
            }
          }
        }
      }
      modules.sort();
      if (!mounted) return;

      setState(() {
        _modules = modules;
        _unfinished = unfinished;
        _scanning = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _error = e.toString();
      });
    }
  }

  String _remoteUrl(String name) => 'https://github.com/$_gitOrg/$name.git';

  void _addLog(String text, {Color color = Colors.white70}) {
    if (!mounted) return;
    setState(() {
      _logSpans.add(TextSpan(
        text: '$text\n',
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: AppFontSize.md,
          color: color,
        ),
      ));
    });
    // Auto-scroll
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _publish() async {
    if (_selected.isEmpty) return;

    // Cache l10n strings before async gaps
    final l10n = context.l10n;

    setState(() {
      _publishing = true;
      _logSpans.clear();
    });
    context.setDialogRunning(true);

    for (final name in _selected.toList()) {
      final modulePath = p.join(widget.projectPath, 'addons', name);

      _addLog(l10n.publishModulesCreatingRepo(name),
          color: Colors.cyan);

      try {
        // Again: the list may be old.
        final state =
            await ModulePublishService.stateOf(modulePath, _remoteUrl(name));
        if (state == ModuleGitState.other) {
          _addLog(
            l10n.publishModulesFailed(name, l10n.publishModulesOtherRepo),
            color: Colors.red,
          );
          continue;
        }

        // 1. Create .gitignore if missing
        final gitignoreFile = File(p.join(modulePath, '.gitignore'));
        if (!await gitignoreFile.exists()) {
          await gitignoreFile.writeAsString(_odooGitignore);
          _addLog('  [+] .gitignore', color: Colors.green);
        }

        // 2. Create README.md if missing
        final readmeFile = File(p.join(modulePath, 'README.md'));
        if (!await readmeFile.exists()) {
          await readmeFile.writeAsString('# $name\n');
          _addLog('  [+] README.md', color: Colors.green);
        }

        // 3. Create GitHub repo via API
        // dart:io, not a curl child process: the token must not be in argv.
        final result = await GitHubApi.createOrgRepo(
          token: _gitToken,
          org: _gitOrg,
          name: name,
        );
        final httpCode = '${result.status}';
        final body = result.body;

        if (httpCode != '201') {
          // Check if repo already exists (422)
          if (httpCode == '422' && body.contains('already exists')) {
            _addLog('  [!] Repo already exists on GitHub, continuing...',
                color: Colors.orange);
          } else {
            final parsed = jsonDecode(body);
            final msg = parsed['message'] ?? 'HTTP $httpCode';
            _addLog(
              l10n.publishModulesFailed(name, msg.toString()),
              color: Colors.red,
            );
            continue;
          }
        } else {
          _addLog('  [+] GitHub repo created', color: Colors.green);
        }

        // 4. git init + add + commit + remote + push
        // The token never goes into the remote URL (it would be stored in
        // .git/config and printed in the log below) nor into argv: only the
        // `push` gets it, through its environment (GitTokenService.authEnv).
        // `label` is what is logged.
        final remoteUrl = _remoteUrl(name);
        final commands = <({String label, List<String> args, bool auth})>[
          (label: 'git init', args: ['init'], auth: false),
          (label: 'git add -A', args: ['add', '-A'], auth: false),
          (
            label: "git commit -m '${ModulePublishService.commitMessage}'",
            args: ['commit', '-m', ModulePublishService.commitMessage],
            auth: false,
          ),
          (
            label: 'git remote add origin $remoteUrl',
            args: ['remote', 'add', 'origin', remoteUrl],
            auth: false,
          ),
          (
            label: 'git branch -M main',
            args: ['branch', '-M', 'main'],
            auth: false,
          ),
          (
            label: 'git push -u origin main',
            args: ['push', '-u', 'origin', 'main'],
            auth: true,
          ),
        ];

        var success = true;
        for (final cmd in commands) {
          if (cmd.args.first == 'commit' &&
              await ModulePublishService.nothingToCommit(modulePath)) {
            continue;
          }
          final r = await runGit(
            cmd.args,
            workingDir: modulePath,
            environment: cmd.auth ? GitTokenService.authEnv(_gitToken) : null,
          );
          if (r.exitCode != 0) {
            // `git commit` gives its reason on stdout.
            final output = [r.stderr as String, r.stdout as String]
                .map((s) => s.replaceAll(_gitToken, '***').trimRight())
                .where((s) => s.isNotEmpty)
                .join('\n');
            // remote add fails if already exists — skip
            if (cmd.args.first == 'remote' &&
                output.contains('already exists')) {
              _addLog('  [!] Remote origin already exists, updating...',
                  color: Colors.orange);
              // Also scrubs a token an older version embedded in this URL.
              await runGit(
                ['remote', 'set-url', 'origin', remoteUrl],
                workingDir: modulePath,
              );
              continue;
            }
            _addLog('  [\u2717] ${cmd.label}', color: Colors.red);
            if (output.isNotEmpty) {
              _addLog('      $output', color: Colors.red);
            }
            success = false;
            break;
          } else {
            _addLog('  [\u2713] ${cmd.label}', color: Colors.green);
          }
        }

        if (success) {
          _selected.remove(name);
          _unfinished.remove(name);
          _addLog(
            l10n.publishModulesSuccess(name),
            color: Colors.greenAccent,
          );
        }
      } catch (e) {
        _addLog(
          l10n.publishModulesFailed(name, e.toString()),
          color: Colors.red,
        );
      }
    }

    // What is still selected did not get through.
    _selected.isEmpty
        ? _addLog('\nDone.', color: Colors.white)
        : _addLog('\n[\u2717] ${_selected.join(', ')}', color: Colors.red);
    if (mounted) {
      setState(() => _publishing = false);
      context.setDialogRunning(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.cloud_upload),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(context.l10n.publishModules),
          ),
          const Spacer(),
          AppDialog.closeButton(context),
        ],
      ),
      content: SizedBox(
        width: AppDialog.widthLg,
        height: AppDialog.heightXl,
        child: _scanning
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      context.l10n.publishModulesScanning,
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              )
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline,
                              color: Colors.red, size: AppIconSize.xxl),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ],
                      ),
                    ),
                  )
                : _modules.isEmpty
                    ? Center(
                        child: Text(
                          context.l10n.publishModulesNoModules,
                          style: const TextStyle(color: Colors.grey),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Info bar
                          Text(
                            '${context.l10n.publishModulesSelect}'
                            '  \u2022  org: $_gitOrg'
                            '  \u2022  ${_modules.length} modules',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: AppFontSize.md,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          // Module list
                          if (!_publishing)
                            Expanded(
                              child: ListView.builder(
                                itemCount: _modules.length,
                                itemBuilder: (ctx, i) {
                                  final name = _modules[i];
                                  final checked =
                                      _selected.contains(name);
                                  return ListTile(
                                    dense: true,
                                    leading: Checkbox(
                                      value: checked,
                                      onChanged: (v) {
                                        setState(() {
                                          if (v == true) {
                                            _selected.add(name);
                                          } else {
                                            _selected.remove(name);
                                          }
                                        });
                                      },
                                    ),
                                    title: Text(
                                      name,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                    subtitle: _unfinished.contains(name)
                                        ? Text(context
                                            .l10n.publishModulesUnfinished)
                                        : null,
                                    onTap: () {
                                      setState(() {
                                        if (checked) {
                                          _selected.remove(name);
                                        } else {
                                          _selected.add(name);
                                        }
                                      });
                                    },
                                  );
                                },
                              ),
                            ),
                          // Log output (shown during/after publish)
                          if (_logSpans.isNotEmpty)
                            Expanded(
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(
                                    AppSpacing.md),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius:
                                      AppRadius.mediumBorderRadius,
                                ),
                                child: SelectionArea(
                                  child: SingleChildScrollView(
                                    controller: _scrollController,
                                    child: Text.rich(
                                      TextSpan(children: _logSpans),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
      ),
      actions: _error != null || _scanning || _modules.isEmpty
          ? null
          : [
              if (!_publishing)
                FilledButton.icon(
                  onPressed:
                      _selected.isEmpty ? null : _publish,
                  icon: const Icon(Icons.cloud_upload,
                      size: AppIconSize.md),
                  label: Text(
                    '${context.l10n.publishModulesPublish}'
                    ' (${_selected.length})',
                  ),
                ),
              if (_publishing)
                const SizedBox(
                  width: AppIconSize.lg,
                  height: AppIconSize.lg,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
    );
  }
}
