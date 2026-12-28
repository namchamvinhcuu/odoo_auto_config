import 'package:flutter/material.dart';
import 'package:odoo_auto_config/l10n/l10n_extension.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';

extension NginxRemovalMessage on BuildContext {
  /// Tells what became of the conf. [removal] is null when nginx was already
  /// gone; [linkedDomain] is all that is known then.
  void showNginxRemoval(String linkedDomain, NginxRemoval? removal) {
    final domain = removal?.domain ?? linkedDomain;
    final warning = removal?.warning;
    final keptAs = removal?.keptAs;
    final message = [
      if (removal?.shared ?? false)
        l10n.nginxStillUsed(domain)
      else if (warning == null)
        l10n.nginxRemoveSuccess(domain)
      else
        l10n.nginxNotFullyApplied(warning),
      if (keptAs != null) l10n.nginxConfKept(keptAs),
    ].join('\n');
    ScaffoldMessenger.of(this).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: warning == null ? null : Colors.red,
      ),
    );
  }
}
