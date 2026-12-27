import 'package:flutter/material.dart';

Color branchColor(String branch) {
  final b = branch.toLowerCase();
  if (b == 'main' || b == 'master') return Colors.green;
  if (b == 'dev' || b == 'develop' || b.startsWith('dev')) {
    return Colors.orange;
  }
  if (b.startsWith('feature') || b.startsWith('feat')) return Colors.blue;
  if (b.startsWith('hotfix') || b.startsWith('fix')) return Colors.red;
  return Colors.cyan;
}

IconData iconForType(String type) {
  switch (type.toLowerCase()) {
    case 'flutter':
      return Icons.flutter_dash;
    case 'react':
    case 'reactjs':
    case 'nextjs':
    case 'next.js':
      return Icons.web;
    case 'dotnet':
    case '.net':
    case 'c#':
      return Icons.developer_mode;
    case 'python':
    case 'odoo':
      return Icons.code;
    case 'rust':
    case 'go':
    case 'java':
      return Icons.terminal;
    default:
      return Icons.folder;
  }
}

Color colorForType(String type) {
  switch (type.toLowerCase()) {
    case 'flutter':
      return Colors.blue;
    case 'react':
    case 'reactjs':
      return Colors.cyan;
    case 'nextjs':
    case 'next.js':
      return Colors.grey;
    case 'dotnet':
    case '.net':
    case 'c#':
      return Colors.purple;
    case 'python':
      return Colors.amber;
    case 'odoo':
      return Colors.deepPurple;
    case 'rust':
      return Colors.orange;
    case 'go':
      return Colors.teal;
    case 'java':
      return Colors.red;
    default:
      return Colors.blueGrey;
  }
}
