import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:odoo_auto_config/models/profile.dart';
import 'package:odoo_auto_config/models/venv_info.dart';
import 'package:odoo_auto_config/services/storage_service.dart';

class ProfileState {
  final List<Profile> profiles;
  final List<VenvInfo> venvs;

  const ProfileState({
    this.profiles = const [],
    this.venvs = const [],
  });
}

class ProfileNotifier extends AsyncNotifier<ProfileState> {
  @override
  Future<ProfileState> build() => _load();

  Future<ProfileState> _load() async {
    final profilesJson = await StorageService.loadProfiles();
    final venvsJson = await StorageService.loadRegisteredVenvs();
    return ProfileState(
      profiles: profilesJson.map((j) => Profile.fromJson(j)).toList(),
      venvs: venvsJson.map((j) => VenvInfo.fromJson(j)).toList(),
    );
  }

  Future<void> add(Profile profile) async {
    await StorageService.addOrUpdateProfile(profile.toJson());
    state = AsyncData(await _load());
  }

  /// Saves only what differs between [old] and [updated].
  Future<PatchResult> updateProfile(Profile old, Profile updated) async {
    final result = await StorageService.patchEntry('profiles', old.id,
        StorageService.changedKeys(old.toJson(), updated.toJson()));
    state = AsyncData(await _load());
    return result;
  }

  Future<void> remove(String id) async {
    await StorageService.removeProfile(id);
    state = AsyncData(await _load());
  }

  Future<void> refresh() async {
    // A list that is already shown stays: another window's save calls this too.
    if (!state.hasValue) state = const AsyncLoading();
    // A failed load must end the loading state, or the screen spins forever.
    state = await AsyncValue.guard(_load);
  }
}

final profileProvider =
    AsyncNotifierProvider<ProfileNotifier, ProfileState>(ProfileNotifier.new);
