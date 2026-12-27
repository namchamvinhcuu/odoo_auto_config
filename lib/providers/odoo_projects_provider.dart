import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/models/json_values.dart';
import 'package:odoo_auto_config/models/project_info.dart';
import 'package:odoo_auto_config/services/nginx_service.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

class OdooProjectsState {
  final List<ProjectInfo> projects;
  final bool gridView;

  const OdooProjectsState({
    this.projects = const [],
    this.gridView = true,
  });

  OdooProjectsState copyWith({
    List<ProjectInfo>? projects,
    bool? gridView,
  }) {
    return OdooProjectsState(
      projects: projects ?? this.projects,
      gridView: gridView ?? this.gridView,
    );
  }
}

class OdooProjectsNotifier extends AsyncNotifier<OdooProjectsState> {
  @override
  Future<OdooProjectsState> build() async {
    final gridView = await _loadViewPreference();
    final projects = await _loadProjects();
    return OdooProjectsState(projects: projects, gridView: gridView);
  }

  Future<List<ProjectInfo>> _loadProjects() async {
    final json = await StorageService.loadProjects();
    final projects = json.map((j) => ProjectInfo.fromJson(j)).toList();
    projects.sort((a, b) {
      if (a.favourite != b.favourite) return a.favourite ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return projects;
  }

  Future<bool> _loadViewPreference() async {
    final settings = await StorageService.loadSettings();
    return boolOf(settings['gridView']) ?? true;
  }

  Future<void> reload() async {
    final current = state.valueOrNull;
    final projects = await _loadProjects();
    state = AsyncData(OdooProjectsState(
      projects: projects,
      gridView: current?.gridView ?? true,
    ));
  }

  /// The project as last loaded: every change made here reloads the list.
  /// Null for an empty path: entries without one are not the same entry.
  ProjectInfo? listed(String path) => state.valueOrNull?.projects
      .where((p) => path.isNotEmpty && p.path == path)
      .firstOrNull;

  /// Refuses a folder that is already listed: replacing its entry would drop the
  /// nginx and database links.
  Future<PatchResult> addProject(ProjectInfo project) async {
    final result = await StorageService.addEntry('projects', project.toJson());
    await reload();
    return result;
  }

  /// Returns conflict message if port conflict, null otherwise.
  Future<String?> checkPortConflict(ProjectInfo project) async {
    return StorageService.checkPortConflict(
        project.httpPort, project.longpollingPort, project.path);
  }

  /// The project is removed even when its nginx cleanup fails: [warning] when
  /// the cleanup was only partly applied, [error] when it did not happen.
  Future<({String? warning, String? error})> deleteProject(
      ProjectInfo project) async {
    String? warning;
    String? error;
    // Another window may have set or removed nginx since [project] was loaded.
    // An unreadable config loads as an empty list, which says nothing.
    final projects = await _loadProjects();
    final saved = StorageService.isConfigUnreadable
        ? project
        // Entries without a path (hand-edited config) are not the same entry.
        : projects
            .where((p) => p.path.isNotEmpty && p.path == project.path)
            .firstOrNull;
    if (saved != null && saved.hasNginx) {
      try {
        warning = await NginxService.removeNginx(saved.nginxSubdomain!);
      } catch (e) {
        debugPrint('[OdooProjectsProvider] nginx cleanup failed for ${project.path}: $e');
        error = e.toString();
      }
    }
    await StorageService.removeProject(project.path);
    await reload();
    return (warning: warning, error: error);
  }

  /// Saves only what differs between [old] and [updated], in one write: [old] may
  /// be older than what another window saved.
  Future<PatchResult> updateProject(
      ProjectInfo old, ProjectInfo updated) async {
    final result = await StorageService.patchEntry('projects', old.path,
        StorageService.changedKeys(old.toJson(), updated.toJson()));
    await reload();
    return result;
  }

  Future<PatchResult> toggleFavourite(ProjectInfo project) =>
      updateProject(project, project.copyWith(favourite: !project.favourite));

  Future<void> toggleGridView() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final newGrid = !current.gridView;
    state = AsyncData(current.copyWith(gridView: newGrid));
    await StorageService.updateSettings((settings) {
      settings['gridView'] = newGrid;
    });
  }
}

final odooProjectsProvider =
    AsyncNotifierProvider<OdooProjectsNotifier, OdooProjectsState>(
        OdooProjectsNotifier.new);
