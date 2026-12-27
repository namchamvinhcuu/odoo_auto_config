import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:odoo_auto_config/constants/app_constants.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/platform_service.dart';
import 'package:odoo_auto_config/widgets/vscode_install_dialog.dart';

/// Opens a project folder in an external application.
mixin OtherProjectsOpenActions<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  Future<void> openInFileManager(String path) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [path], runInShell: true);
      } else if (Platform.isWindows) {
        await Process.run('explorer', [path], runInShell: true);
      } else {
        await Process.run('xdg-open', [path], runInShell: true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.couldNotOpen(path))),
        );
      }
    }
  }

  Future<void> openInTerminal(String path) async {
    final ok = await PlatformService.openInTerminal(path);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpenTerminal)),
      );
    }
  }

  Future<void> openInVscode(String path) async {
    final installed = await PlatformService.isVscodeInstalled();
    if (!installed) {
      if (!mounted) return;
      AppDialog.show(
        context: context,
        builder: (ctx) => const VscodeInstallDialog(),
      );
      return;
    }
    final ok = await PlatformService.openInVscode(path);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpenVscode)),
      );
    }
  }

  Future<void> openInVisualStudio(String path) async {
    final slnFiles = PlatformService.findSlnFiles(path);
    if (slnFiles.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.noSlnFileFound)),
      );
      return;
    }

    String slnPath;
    if (slnFiles.length == 1) {
      slnPath = slnFiles.first;
    } else {
      // Cho user chọn khi có nhiều .sln files
      final selected = await AppDialog.show<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Text(context.l10n.selectSlnFile),
              const Spacer(),
              AppDialog.closeButton(ctx),
            ],
          ),
          content: SizedBox(
            width: AppDialog.widthSm,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: slnFiles
                  .map(
                    (f) => ListTile(
                      leading: const Icon(Icons.description),
                      title: Text(p.basename(f)),
                      subtitle: Text(f, style: const TextStyle(fontSize: AppFontSize.xs)),
                      onTap: () => Navigator.pop(ctx, f),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      );
      if (selected == null) return;
      slnPath = selected;
    }

    final success = await PlatformService.openInVisualStudio(slnPath);
    if (!success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.couldNotOpenVisualStudio)),
      );
    }
  }
}
