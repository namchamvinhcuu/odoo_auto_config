// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Workspace Configuration';

  @override
  String get navOdooProjects => 'Odoo Projects';

  @override
  String get navProfiles => 'Profiles';

  @override
  String get navPythonCheck => 'Python Check';

  @override
  String get navVenvManager => 'Venv Manager';

  @override
  String get navVscodeConfig => 'VSCode Config';

  @override
  String get navSettings => 'Settings';

  @override
  String get cancel => 'Cancel';

  @override
  String get general => 'General';

  @override
  String get cloneOdooSource => 'Clone Odoo';

  @override
  String get cloneOdooTitle => 'Clone Odoo Source';

  @override
  String get cloneOdooSubtitle =>
      'Clone Odoo source code from GitHub for development.';

  @override
  String get cloneOdooFolder => 'Folder Name';

  @override
  String get shallowClone => 'Shallow clone (--depth 1, faster download)';

  @override
  String get cloning => 'Cloning...';

  @override
  String get delete => 'Delete';

  @override
  String get save => 'Save';

  @override
  String get create => 'Create';

  @override
  String get edit => 'Edit';

  @override
  String get import_ => 'Import';

  @override
  String get close => 'Close';

  @override
  String updateAvailable(String current, String latest) {
    return 'Update available: $current → $latest';
  }

  @override
  String get updateNow => 'Update now';

  @override
  String get dismiss => 'Dismiss';

  @override
  String configUnreadableInPlace(String path) {
    return 'The app cannot read its config file, so your projects and settings are not shown. Your data is still in $path. Fix that file (valid JSON, UTF-8, original structure) and the app loads it again by itself. If you change anything in the app first, the file is renamed to a .corrupt copy.';
  }

  @override
  String configUnreadableMovedAside(String path, String name) {
    return 'The app could not read its config file and started a new one. Your old data is in $path. To get it back: open the folder, fix that file (valid JSON, UTF-8, original structure), close every app window, delete the new $name, then rename the fixed file to $name. Changes made since then are lost. The old file contains tokens and passwords, so delete it if you do not need it.';
  }

  @override
  String configSaveFailed(String error) {
    return 'Your last change was not saved to the config file, although the app may still show it. Fix the cause, then make the change again. $error';
  }

  @override
  String get userManual => 'User Manual';

  @override
  String get updateDownloadFailed =>
      'Failed to download update. Please try again.';

  @override
  String get updateInstallFailed =>
      'Failed to install update. Please try again.';

  @override
  String get updateCheckFailed =>
      'Could not check for updates. Check the network and try again.';

  @override
  String updateConfirm(String version) {
    return 'Version $version is downloaded now. Then all windows of this app close, the Odoo servers started from it stop, and the app opens again. Finish or cancel running work (installs, database restores) in every window first.';
  }

  @override
  String updateConfirmPortable(String version) {
    return 'Version $version is downloaded now. Then all windows of this app close and the Odoo servers started from it stop. Wait a few seconds and open the app again yourself. Finish or cancel running work (installs, database restores) in every window first.';
  }

  @override
  String get updateOpenReleasePage => 'Open download page';

  @override
  String get install => 'Install';

  @override
  String get refresh => 'Refresh';

  @override
  String get rescan => 'Rescan';

  @override
  String get rename => 'Rename';

  @override
  String get browse => 'Browse...';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSubtitle => 'Customize theme and appearance.';

  @override
  String get themeMode => 'Theme';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get accentColor => 'Accent Color';

  @override
  String get preview => 'Preview';

  @override
  String get filledButton => 'Filled Button';

  @override
  String get tonalButton => 'Tonal Button';

  @override
  String get outlined => 'Outlined';

  @override
  String get language => 'Language';

  @override
  String get projectsTitle => 'Odoo Projects';

  @override
  String get projectsSubtitle =>
      'All Odoo projects with quick access. Import existing or create new ones.';

  @override
  String get projectsSearchHint => 'Search by name, path, label, port...';

  @override
  String get projectsEmpty =>
      'No projects yet. Use Quick Create or Import to add.';

  @override
  String get projectsNoMatch => 'No projects match your search.';

  @override
  String projectHttpPort(int port) {
    return 'HTTP: $port';
  }

  @override
  String projectLpPort(int port) {
    return 'LP: $port';
  }

  @override
  String get openInVscode => 'Open in VSCode';

  @override
  String get openInVisualStudio => 'Open in Visual Studio';

  @override
  String get noSlnFileFound => 'No .sln file found in project directory';

  @override
  String get selectSlnFile => 'Select solution file';

  @override
  String get couldNotOpenVisualStudio => 'Could not open Visual Studio';

  @override
  String get gitPull => 'Git Pull';

  @override
  String get gitFetchFailed =>
      'Fetch failed — remote status may be outdated. Check network/credentials and retry.';

  @override
  String gitPullTitle(String name) {
    return 'Git Pull — $name';
  }

  @override
  String get gitPullNoScript =>
      'git-repositories script not found in project directory (.sh or .ps1)';

  @override
  String get gitPullRunning => 'Running...';

  @override
  String get gitPullDone => 'Done!';

  @override
  String gitPullFailed(int code) {
    return 'Script failed with exit code $code';
  }

  @override
  String get gitPullNotARepo => 'This project is not a git repository';

  @override
  String get gitPullRebase => 'Pull (rebase)';

  @override
  String get gitPullRebaseAndPush => 'Pull (rebase) & push';

  @override
  String get gitDivergedHint =>
      'Local and remote have diverged. Pull (rebase) puts your local commits on top of the remote ones.';

  @override
  String get gitPushBehindHint =>
      'The remote has commits you don\'t have yet. Pull (rebase) & push brings them in, then pushes again.';

  @override
  String get gitPullRebaseAborted =>
      'Rebase hit a conflict and was cancelled — the repo is back as it was. Resolve it manually in a terminal.';

  @override
  String get gitPullRebaseStashConflict =>
      'Rebased, but your uncommitted changes conflicted with the new commits. They are also kept in `git stash list` (autostash). Resolve the conflicted files before committing.';

  @override
  String get gitPullRebaseStuck =>
      'Rebase stopped and could not be cancelled — the repo is still mid-rebase. Run `git rebase --abort` in a terminal.';

  @override
  String get gitPullRebaseRefused =>
      'A rebase, merge, cherry-pick or revert is already in progress in this repo. Finish or abort it in a terminal first.';

  @override
  String gitHeadOtherBranch(String actual, String expected) {
    return 'Nothing was done: this repo is now on branch \"$actual\", not on \"$expected\". It may have been switched outside this app. Check the branch, then try again.';
  }

  @override
  String get gitHeadDetached =>
      'Nothing was done: this repo is not on any branch (detached HEAD). Switch to a branch first.';

  @override
  String get gitSelectivePull => 'Selective Pull';

  @override
  String gitSelectivePullTitle(String name) {
    return 'Selective Pull — $name';
  }

  @override
  String get gitSearchRepo => 'Search repository...';

  @override
  String gitSelectedRepos(int count) {
    return 'Selected repositories ($count)';
  }

  @override
  String get gitNoReposFound => 'No git repositories found in addons/';

  @override
  String get gitClearList => 'Clear list';

  @override
  String get gitPullSelected => 'Pull selected';

  @override
  String get gitCommit => 'Git Commit';

  @override
  String gitCommitTitle(String name) {
    return 'Git Commit — $name';
  }

  @override
  String get gitCommitMessage => 'Commit message';

  @override
  String get gitCommitMessageHint => 'Describe your changes...';

  @override
  String get gitCommitNoChanges => 'No changes to commit';

  @override
  String get gitCommitDone => 'Committed successfully!';

  @override
  String gitCommitAlreadyDone(String name) {
    return '$name: already done in this window. To commit newer changes, open this dialog again.';
  }

  @override
  String gitCommitFailed(int code) {
    return 'Commit failed with exit code $code';
  }

  @override
  String gitCommitConflicts(String files) {
    return 'Nothing committed, these files still have a conflict: $files. Resolve it and tick them, or run git add on them in a terminal.';
  }

  @override
  String gitCommitPartialMerge(String files) {
    return 'Nothing committed: a merge is in progress and can only be committed as a whole. Staged but not ticked: $files. Tick them too, or unstage them.';
  }

  @override
  String gitCommitBlocked(String files) {
    return 'Nothing committed: these deletions have to be committed too, something new has their place: $files. Tick them as well.';
  }

  @override
  String gitCommitLeftOut(String files) {
    return 'Not in this commit: $files';
  }

  @override
  String gitCommitOutdated(String files) {
    return 'Nothing committed, these files have changed since the list was read: $files. Refresh the list.';
  }

  @override
  String gitCommitNestedRepo(String path) {
    return '$path is left out, there is another git repository in it.';
  }

  @override
  String get gitCommitAndPush => 'Commit & Push';

  @override
  String get gitCommitOnly => 'Commit';

  @override
  String get gitPushAfterCommit => 'Push after commit';

  @override
  String gitPushTitle(String name) {
    return 'Git Push — $name';
  }

  @override
  String get gitPushDone => 'Pushed!';

  @override
  String gitPushFailed(int code) {
    return 'Push failed with exit code $code';
  }

  @override
  String get gitSelectAll => 'Select all';

  @override
  String get gitDeselectAll => 'Deselect all';

  @override
  String gitStagedFiles(int count) {
    return '$count file(s) selected';
  }

  @override
  String get gitNoReposWithChanges => 'No repositories with changes found';

  @override
  String get openFolder => 'Open folder';

  @override
  String get openInTerminal => 'Open in Terminal';

  @override
  String get openInBrowser => 'Open in browser';

  @override
  String get back => 'Back';

  @override
  String get forward => 'Forward';

  @override
  String get removeFromList => 'Remove from list';

  @override
  String get deleteProjectTitle => 'Delete project?';

  @override
  String deleteProjectConfirm(String name) {
    return 'Remove \"$name\" from the list?';
  }

  @override
  String get alsoDeleteFromDisk => 'Also delete project directory from disk';

  @override
  String deletedPath(String path) {
    return 'Deleted: $path';
  }

  @override
  String failedToDelete(String error) {
    return 'Failed to delete: $error';
  }

  @override
  String couldNotOpen(String path) {
    return 'Could not open: $path';
  }

  @override
  String get couldNotOpenVscode => 'Could not open VSCode';

  @override
  String get couldNotOpenTerminal => 'Could not open Terminal';

  @override
  String get editProject => 'Edit Project';

  @override
  String get importExistingProject => 'Import Existing Project';

  @override
  String get projectDirectory => 'Project Directory';

  @override
  String get browseToSelect => 'Browse to select...';

  @override
  String get portsAutoDetected => 'Ports auto-detected from odoo.conf';

  @override
  String get projectName => 'Project Name';

  @override
  String get descriptionOptional => 'Description (optional)';

  @override
  String get descriptionHint => 'e.g. Polish tax project for client X';

  @override
  String get httpPort => 'HTTP Port';

  @override
  String get longpollingPort => 'Longpolling Port';

  @override
  String get selectProjectDirectory => 'Select existing Odoo project directory';

  @override
  String get quickCreateTitle => 'Quick Create';

  @override
  String get noProfilesFound => 'No profiles found. Create a profile first.';

  @override
  String get profile => 'Profile';

  @override
  String get baseDirectory => 'Base Directory';

  @override
  String get projectNameHint => 'e.g. my_odoo_project';

  @override
  String get portsMustBeDifferent =>
      'HTTP and longpolling ports must be different';

  @override
  String get creating => 'Creating...';

  @override
  String get createProject => 'Create Project';

  @override
  String get done => 'Done!';

  @override
  String get profilesTitle => 'Profiles';

  @override
  String get newProfile => 'New Profile';

  @override
  String get profilesSubtitle =>
      'Save venv + odoo-bin + settings as a profile for quick project creation.';

  @override
  String get profilesEmpty => 'No profiles yet. Create one to get started.';

  @override
  String get deleteProfileTitle => 'Delete profile?';

  @override
  String deleteProfileConfirm(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get editProfile => 'Edit Profile';

  @override
  String get profileName => 'Profile Name';

  @override
  String get profileNameHint => 'e.g. Odoo 17';

  @override
  String get virtualEnvironment => 'Virtual Environment';

  @override
  String get selectVenv => 'Select venv';

  @override
  String get odooBinPath => 'odoo-bin Path';

  @override
  String get odooBinPathHint => '/path/to/odoo/odoo-bin';

  @override
  String get selectOdooBin => 'Select odoo-bin';

  @override
  String get odooSourceDirectory => 'Odoo Source Code Directory';

  @override
  String get odooSourceHint => '/path/to/odoo (will be symlinked)';

  @override
  String get selectOdooSourceDirectory => 'Select Odoo source code directory';

  @override
  String get odooVersion => 'Odoo Version';

  @override
  String odooVersionLabel(String version) {
    return 'Odoo $version';
  }

  @override
  String get databaseConnection => 'Database Connection';

  @override
  String get host => 'Host';

  @override
  String get port => 'Port';

  @override
  String get user => 'User';

  @override
  String get password => 'Password';

  @override
  String get passwordHint => 'Leave empty to auto-generate';

  @override
  String get sslMode => 'SSL Mode';

  @override
  String get sslModeHint => 'prefer, disable, require';

  @override
  String venvLabel(String path) {
    return 'Venv: $path';
  }

  @override
  String odooBinLabel(String path) {
    return 'odoo-bin: $path';
  }

  @override
  String odooSrcLabel(String path) {
    return 'odoo src: $path';
  }

  @override
  String dbLabel(String user, String host, String port) {
    return 'db: $user@$host:$port';
  }

  @override
  String get pythonCheckTitle => 'Python Configuration Check';

  @override
  String get pythonCheckSubtitle =>
      'Detect installed Python versions, pip, and venv module availability.';

  @override
  String get scanningPython => 'Scanning for Python installations...';

  @override
  String get error => 'Error';

  @override
  String get noPythonFound => 'No Python Found';

  @override
  String get noPythonFoundSubtitle =>
      'No Python installation detected. Please install Python 3.8+.';

  @override
  String pythonVersion(String version) {
    return 'Python $version';
  }

  @override
  String pathLabel(String path) {
    return 'Path: $path';
  }

  @override
  String pipVersion(String version) {
    return 'pip $version';
  }

  @override
  String get venvModule => 'venv module';

  @override
  String get venvTitle => 'Virtual Environments';

  @override
  String get registered => 'Registered';

  @override
  String get scan => 'Scan';

  @override
  String get createNew => 'Create New';

  @override
  String get venvRegisteredSubtitle =>
      'Saved virtual environments for quick access.';

  @override
  String get noRegisteredVenvs => 'No registered venvs';

  @override
  String get noRegisteredVenvsSubtitle =>
      'Create a new venv or scan & register existing ones.';

  @override
  String get scanSubtitle =>
      'Scan a directory to find existing virtual environments.';

  @override
  String get scanDirectory => 'Scan Directory';

  @override
  String get scanning => 'Scanning...';

  @override
  String get scanningVenvs => 'Scanning for virtual environments...';

  @override
  String get noVenvsFound => 'No virtual environments found';

  @override
  String get noVenvsFoundSubtitle =>
      'Try scanning a different directory or increase depth.';

  @override
  String get registerThisVenv => 'Register this venv';

  @override
  String get registeredChip => 'Registered';

  @override
  String get listInstalledPackages => 'List installed packages';

  @override
  String get pipInstallPackage => 'pip install package';

  @override
  String get installRequirements => 'Install requirements.txt';

  @override
  String get valid => 'Valid';

  @override
  String get broken => 'Broken';

  @override
  String get deleteVenvTitle => 'Delete virtual environment?';

  @override
  String deleteVenvConfirm(String name) {
    return 'Remove \"$name\" from registered list?';
  }

  @override
  String get alsoDeleteVenvFromDisk => 'Also delete venv directory from disk';

  @override
  String registeredVenv(String name) {
    return 'Registered: $name';
  }

  @override
  String get filePNotFound => 'File not found';

  @override
  String get renameVenv => 'Rename venv';

  @override
  String get labelField => 'Label';

  @override
  String get labelHint => 'e.g. Odoo 17 Production';

  @override
  String get createVenvSubtitle =>
      'Create a Python virtual environment for your Odoo project.';

  @override
  String get pythonVersionLabel => 'Python Version';

  @override
  String pythonVersionDetail(String version, String path) {
    return 'Python $version ($path)';
  }

  @override
  String get noPythonWithVenv => 'No Python with venv support found';

  @override
  String get targetDirectory => 'Target Directory';

  @override
  String get venvName => 'Virtual Environment Name';

  @override
  String get venvNameHint => 'venv';

  @override
  String get createVenv => 'Create Venv';

  @override
  String get installedPackages => 'Installed Packages';

  @override
  String packagesCount(int count) {
    return '$count packages';
  }

  @override
  String get searchPackages => 'Search packages...';

  @override
  String errorLabel(String error) {
    return 'Error: $error';
  }

  @override
  String get packageHeader => 'Package';

  @override
  String get versionHeader => 'Version';

  @override
  String get noPackagesFound => 'No packages found.';

  @override
  String installPackagesTitle(String name) {
    return 'Install Packages — $name';
  }

  @override
  String get packagesField => 'Package(s)';

  @override
  String get packagesFieldHint => 'e.g. requests paramiko flask>=2.0';

  @override
  String get outputPlaceholder => 'Output will appear here...';

  @override
  String get vscodeConfigTitle => 'VSCode Configuration';

  @override
  String get vscodeConfigSubtitle =>
      'Generate .vscode/launch.json for Odoo debug.';

  @override
  String get configurationName => 'Configuration Name';

  @override
  String get configurationNameHint => 'e.g. Debug Polish Tax Odoo';

  @override
  String get projectDirectoryVscode =>
      'Project Directory (where .vscode/ will be created)';

  @override
  String get noRegisteredVenvsHint => 'No registered venvs';

  @override
  String get generating => 'Generating...';

  @override
  String get generateLaunchJson => 'Generate launch.json';

  @override
  String get previewLabel => 'Preview:';

  @override
  String get folderStructureTitle => 'Generate Folder Structure';

  @override
  String get folderStructureSubtitle =>
      'Create a standard Odoo development project structure.';

  @override
  String get generateStructure => 'Generate Structure';

  @override
  String get addons => 'addons';

  @override
  String get thirdPartyAddons => 'third_party_addons';

  @override
  String get config => 'config';

  @override
  String get venv => 'venv';

  @override
  String get noOutputYet => 'No output yet...';

  @override
  String get colorOdooPurple => 'Odoo Purple';

  @override
  String get colorBlue => 'Blue';

  @override
  String get colorTeal => 'Teal';

  @override
  String get colorGreen => 'Green';

  @override
  String get colorOrange => 'Orange';

  @override
  String get colorRed => 'Red';

  @override
  String get colorPink => 'Pink';

  @override
  String get colorIndigo => 'Indigo';

  @override
  String get colorCyan => 'Cyan';

  @override
  String get colorDeepPurple => 'Deep Purple';

  @override
  String get colorAmber => 'Amber';

  @override
  String get colorBrown => 'Brown';

  @override
  String get installPython => 'Install Python';

  @override
  String get installPythonTitle => 'Install Python';

  @override
  String get installPythonSubtitle =>
      'Select a Python version to install using your system package manager.';

  @override
  String get selectVersion => 'Select Version';

  @override
  String get installing => 'Installing...';

  @override
  String get installComplete => 'Installation complete! Rescanning...';

  @override
  String get installFailed => 'Installation failed. Check log for details.';

  @override
  String get uninstallPython => 'Uninstall Python';

  @override
  String uninstallPythonConfirm(String version) {
    return 'Are you sure you want to uninstall Python $version?';
  }

  @override
  String get uninstalling => 'Uninstalling...';

  @override
  String get symlinkErrorTitle => 'Cannot create symlink';

  @override
  String get symlinkErrorDesc =>
      'Windows requires Developer Mode to create symbolic links. The project was not created.';

  @override
  String get symlinkErrorSteps => 'How to enable Developer Mode:';

  @override
  String get symlinkErrorStep1 => '1. Open Windows Settings (Win + I)';

  @override
  String get symlinkErrorStep2 => '2. Go to System > For developers';

  @override
  String get symlinkErrorStep3 => '3. Turn on Developer Mode';

  @override
  String get symlinkErrorStep4 => '4. Come back and try again';

  @override
  String get symlinkErrorRetry =>
      'After enabling Developer Mode, try creating the project again.';

  @override
  String get packageManagerNotFound => 'Package manager not found';

  @override
  String get packageManagerNotFoundWindows =>
      'winget is required to install Python. Please install App Installer from Microsoft Store.';

  @override
  String get packageManagerNotFoundMac =>
      'Homebrew is required. Install it from https://brew.sh';

  @override
  String get packageManagerNotFoundLinux =>
      'apt and pkexec (polkit) are required to install Python.';

  @override
  String get navOtherProjects => 'Other Projects';

  @override
  String get wsTitle => 'Other Projects';

  @override
  String get wsSubtitle =>
      'Manage all your development projects. Quick access and open in VSCode.';

  @override
  String get wsSearchHint => 'Search by name, path, type...';

  @override
  String get wsEmpty => 'No workspaces yet. Import a directory to get started.';

  @override
  String get wsNoMatch => 'No workspaces match your search.';

  @override
  String get wsFilterByType => 'Filter by type';

  @override
  String get wsShowAll => 'Show all';

  @override
  String get wsDeleteTitle => 'Remove workspace?';

  @override
  String wsDeleteConfirm(String name) {
    return 'Remove \"$name\" from the list?';
  }

  @override
  String get wsImport => 'Import Workspace';

  @override
  String get wsEdit => 'Edit Workspace';

  @override
  String get wsDirectory => 'Directory';

  @override
  String get wsSelectDirectory => 'Select workspace directory';

  @override
  String get wsName => 'Name';

  @override
  String get wsType => 'Type';

  @override
  String get wsTypeHint => 'e.g. Flutter, React, .NET';

  @override
  String get wsSelectType => 'Select type';

  @override
  String get wsDescriptionHint => 'e.g. Client X frontend project';

  @override
  String get wsizeSmall => 'Small';

  @override
  String get wsizeMedium => 'Medium';

  @override
  String get wsizeLarge => 'Large';

  @override
  String get wsViewList => 'List view';

  @override
  String get wsViewGrid => 'Grid view';

  @override
  String get favourite => 'Add to favourites';

  @override
  String get unfavourite => 'Remove from favourites';

  @override
  String get showFavouritesOnly => 'Favourites only';

  @override
  String get showGitPendingOnly => 'Projects with pending Git changes';

  @override
  String get showPullPendingOnly => 'Projects that need a pull';

  @override
  String pullAllProjects(int count) {
    return 'Pull all ($count)';
  }

  @override
  String pullAllProjectsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count projects',
      one: '1 project',
    );
    return 'Pull all — $_temp0';
  }

  @override
  String get wsPort => 'Port (optional)';

  @override
  String get wsPortHint => 'e.g. 3000, 8080';

  @override
  String get nginxSettings => 'Nginx Reverse Proxy';

  @override
  String get nginxConfDir => 'conf.d Directory';

  @override
  String get nginxConfDirHint => 'e.g. /path/to/conf.d';

  @override
  String get nginxDomainSuffix => 'Domain Suffix';

  @override
  String get nginxDomainSuffixHint => 'e.g. .namchamvinhcuu.test';

  @override
  String get nginxContainerName => 'Docker Container Name';

  @override
  String get nginxContainerNameHint => 'e.g. nginx';

  @override
  String get nginxSetup => 'Setup Nginx';

  @override
  String get nginxRemove => 'Remove Nginx';

  @override
  String nginxDomain(String domain) {
    return '$domain';
  }

  @override
  String nginxSetupSuccess(String domain) {
    return 'Nginx configured: $domain';
  }

  @override
  String nginxRemoveSuccess(String domain) {
    return 'Nginx removed: $domain';
  }

  @override
  String nginxFailed(String error) {
    return 'Nginx error: $error';
  }

  @override
  String odooConfUpdateFailed(String error) {
    return 'Failed to update odoo.conf: $error';
  }

  @override
  String odooConfPortLineMissing(String keys) {
    return 'Port not updated: odoo.conf has no line for $keys';
  }

  @override
  String odooConfOutsideProject(String path) {
    return 'Port not updated: the server uses a conf outside the project folder, edit it by hand: $path';
  }

  @override
  String odooPortFixedByLaunchJson(int port) {
    return 'The server will still use port $port: it is set in .vscode/launch.json';
  }

  @override
  String nginxNotFullyApplied(String error) {
    return 'Nginx config changed but not fully applied: $error';
  }

  @override
  String nginxStillUsed(String domain) {
    return 'Unlinked. $domain keeps running because another project uses the same Nginx config.';
  }

  @override
  String nginxConfKept(String file) {
    return 'The config was not exactly what the app writes, so it was kept as $file in the same folder.';
  }

  @override
  String nginxPortsUnclear(String file, String ports) {
    return 'The project has the new port, but it is unclear which one to replace in $file, so that file was not changed. Edit it yourself and reload Nginx. New port: $ports.';
  }

  @override
  String portMismatch(String place, String ports) {
    return '$place still uses $ports. Edit the project and save it to apply the project\'s ports.';
  }

  @override
  String get nginxNotConfigured => 'Configure Nginx in Settings first';

  @override
  String nginxConfirmRemove(String name) {
    return 'Remove nginx config for \"$name\"?';
  }

  @override
  String get nginxNoPort => 'Set a port first to setup Nginx';

  @override
  String get nginxSaved => 'Nginx settings saved';

  @override
  String get nginxSubdomain => 'Subdomain';

  @override
  String nginxPreviewDomain(String domain) {
    return 'Domain: $domain';
  }

  @override
  String get dockerStatus => 'Docker';

  @override
  String get dockerInstalled => 'Installed';

  @override
  String get dockerNotInstalled => 'Not installed';

  @override
  String get dockerRunning => 'Running';

  @override
  String get dockerStopped => 'Stopped';

  @override
  String get startDockerDesktop => 'Start Docker';

  @override
  String dockerStartDenied(String command) {
    return 'Docker is running, but your user may not use it. Run this in a terminal, then log out and in again: $command';
  }

  @override
  String dockerStartFailed(String error) {
    return 'Docker could not be started: $error';
  }

  @override
  String get dockerStartNoAnswer =>
      'Docker was started but does not answer yet. Check again in a moment.';

  @override
  String get envCheckFailed =>
      'The check failed, so it is unknown what is installed';

  @override
  String get starting => 'Starting...';

  @override
  String get dockerInstall => 'Install Docker';

  @override
  String get dockerInstallTitle => 'Install Docker';

  @override
  String get dockerInstallSubtitle =>
      'Install Docker Desktop using your system package manager.';

  @override
  String dockerVersion(String version) {
    return '$version';
  }

  @override
  String get dockerOpenDesktop =>
      'Please open Docker Desktop to start the daemon.';

  @override
  String get nginxInitTitle => 'Initialize Nginx Project';

  @override
  String get nginxInitSubtitle =>
      'Create nginx folder structure with docker-compose, SSL certs, and config.';

  @override
  String get nginxInitBaseDir => 'Base Directory';

  @override
  String get nginxInitFolderName => 'Folder Name';

  @override
  String get nginxInitDomain => 'Domain (for SSL cert)';

  @override
  String get nginxInitDomainHint => 'e.g. namchamvinhcuu.test';

  @override
  String get nginxImport => 'Import Existing';

  @override
  String get nginxPortCheck => 'Port Check';

  @override
  String nginxPortFree(int port) {
    return 'Port $port is available';
  }

  @override
  String nginxPortInUse(int port, String process, String pid) {
    return 'Port $port is in use by $process (PID: $pid)';
  }

  @override
  String nginxPortDocker(int port, String name) {
    return 'Port $port — Docker container \"$name\"';
  }

  @override
  String get nginxDockerRunning => 'Docker nginx is running';

  @override
  String get nginxDockerStopped => 'Docker nginx is not running';

  @override
  String get dockerNotInstalledBanner =>
      'Docker is not installed. Install Docker to use all features.';

  @override
  String get dockerNotRunningBanner =>
      'Docker daemon is not running. Start Docker Desktop to use all features.';

  @override
  String get dockerGoToSettings => 'Go to Settings';

  @override
  String get nginxKillProcess => 'Kill Process';

  @override
  String nginxKillConfirm(String process, String pid, int port) {
    return 'Kill $process (PID: $pid) to free port $port?';
  }

  @override
  String nginxKillSuccess(int port) {
    return 'Process killed. Port $port is now free.';
  }

  @override
  String nginxKillFailed(String error) {
    return 'Failed to kill process: $error';
  }

  @override
  String get nginxLocalDetected => 'Local nginx detected';

  @override
  String get nginxLocalDisableHint =>
      'To disable local nginx from auto-starting:';

  @override
  String get nginxLocalDisableMac =>
      'sudo brew services stop nginx\nsudo launchctl disable system/org.nginx.nginx';

  @override
  String get nginxLocalDisableLinux =>
      'sudo systemctl stop nginx\nsudo systemctl disable nginx';

  @override
  String get nginxLocalDisableWindows =>
      'net stop nginx\nsc config nginx start= disabled';

  @override
  String get nginxInitCreate => 'Create Structure';

  @override
  String get nginxDeleteTitle => 'Delete Nginx Configuration?';

  @override
  String get nginxDeleteConfirmText =>
      'This will remove nginx settings from the app.';

  @override
  String get nginxDeleteAlsoFolder => 'Also delete nginx folder from disk';

  @override
  String get nginxDeleted => 'Nginx configuration removed';

  @override
  String nginxInitSuccess(String path) {
    return 'Nginx project created at $path';
  }

  @override
  String nginxInitFailed(String error) {
    return 'Failed: $error';
  }

  @override
  String get nginxInitMkcertRequired =>
      'mkcert is required to generate SSL certificates';

  @override
  String get nginxInitMkcertInstall =>
      'Click the button below to install mkcert automatically.';

  @override
  String get nginxInvalidSubdomain =>
      'Only lowercase letters, numbers and hyphens allowed';

  @override
  String get nginxDomainConflict => 'This subdomain is already in use';

  @override
  String get nginxLink => 'Link existing Nginx';

  @override
  String get nginxLinkSubdomain => 'Existing subdomain';

  @override
  String get nginxLinkHint => 'Select the conf already created';

  @override
  String nginxLinked(String domain) {
    return 'Linked to $domain';
  }

  @override
  String nginxPortConflict(int port, String name) {
    return 'Port $port is already proxied by \"$name\"';
  }

  @override
  String get postgresStatus => 'PostgreSQL Client Tools';

  @override
  String get postgresInstalled => 'Installed';

  @override
  String get postgresNotInstalled => 'Not installed';

  @override
  String get postgresRunning => 'Server running';

  @override
  String get postgresStopped => 'Server stopped';

  @override
  String get postgresInstall => 'Install';

  @override
  String get postgresInstallTitle => 'Install PostgreSQL Client Tools';

  @override
  String get postgresInstallSubtitle =>
      'Install client tools (psql, pg_dump, pg_restore, createdb, dropdb) to manage PostgreSQL databases.';

  @override
  String get postgresClientTools => 'Client Tools';

  @override
  String get postgresClientNote =>
      'Optional — Client tools (psql, pg_dump...) for manual database operations. Not required if you use PostgreSQL Docker, as Odoo connects directly and tools are available inside the container.';

  @override
  String get postgresToolAvailable => 'Available';

  @override
  String get postgresToolMissing => 'Missing';

  @override
  String get postgresServerStatus => 'Server Status';

  @override
  String get postgresNoServer =>
      'No PostgreSQL server detected (local or Docker)';

  @override
  String get postgresContainer => 'Container';

  @override
  String get postgresImage => 'Image';

  @override
  String get postgresService => 'Service';

  @override
  String get postgresPort => 'Port';

  @override
  String get postgresReady => 'Accepting connections';

  @override
  String get postgresNotReady => 'Not responding';

  @override
  String get postgresContainerRunning => 'Running';

  @override
  String get postgresContainerStopped => 'Stopped';

  @override
  String get postgresSetupDocker => 'Setup PostgreSQL Docker';

  @override
  String get postgresSetupTitle => 'Setup PostgreSQL Docker';

  @override
  String get postgresSetupSubtitle =>
      'Create a PostgreSQL Docker project with docker-compose.';

  @override
  String get postgresSetupBaseDir => 'Base directory';

  @override
  String get postgresSetupFolderName => 'Folder name';

  @override
  String get postgresSetupContainerName => 'Container name';

  @override
  String get postgresSetupImage => 'Docker image';

  @override
  String get postgresSetupUser => 'Database user';

  @override
  String get postgresSetupPassword => 'Database password';

  @override
  String get postgresSetupDbName => 'Default database';

  @override
  String get postgresSetupPort => 'Host port';

  @override
  String get postgresSetupNetwork => 'Docker network';

  @override
  String postgresSetupSuccess(String path) {
    return 'PostgreSQL Docker project created at $path';
  }

  @override
  String get importPython => 'Import Python';

  @override
  String get importPythonTitle => 'Select Python executable';

  @override
  String get importPythonFilter =>
      'Python executable|python3*;python*;python.exe';

  @override
  String get importPythonInvalid => 'Not a valid Python executable';

  @override
  String get importPythonDuplicate => 'This Python is already in the list';

  @override
  String importPythonSuccess(String version) {
    return 'Added Python $version';
  }

  @override
  String get installVscode => 'Install VSCode';

  @override
  String get installVscodeSubtitle =>
      'Visual Studio Code is not installed. Install it to open projects directly from the app.';

  @override
  String get envSetupTitle => 'Environment';

  @override
  String get envSetupSubtitle =>
      'Check and install prerequisites for Odoo development.';

  @override
  String get envGit => 'Git';

  @override
  String get envGitDesc =>
      'Version control — required to clone Odoo source code.';

  @override
  String get envDocker => 'Docker';

  @override
  String get envDockerDesc =>
      'Container runtime for nginx reverse proxy and PostgreSQL.';

  @override
  String get envPython => 'Python';

  @override
  String get envPythonDesc =>
      'Required runtime for Odoo. Python 3.10+ recommended.';

  @override
  String envPythonVersions(int count) {
    return '$count version(s) found';
  }

  @override
  String get envNginx => 'Nginx';

  @override
  String get envNginxDesc =>
      'Reverse proxy for HTTPS local development domains.';

  @override
  String get envNginxConfigured => 'Configured';

  @override
  String get envNginxNotConfigured => 'Not configured';

  @override
  String get envVscode => 'VSCode';

  @override
  String get envVscodeDesc => 'Recommended editor with Odoo debug support.';

  @override
  String get envCheckAll => 'Check All';

  @override
  String get envAllGood => 'All prerequisites are ready!';

  @override
  String envSomeIssues(int count) {
    return '$count item(s) need attention';
  }

  @override
  String get installed => 'Installed';

  @override
  String get notInstalled => 'Not installed';

  @override
  String get gitInstallTitle => 'Install Git';

  @override
  String get gitInstallSubtitle =>
      'Git is required for cloning Odoo source code.';

  @override
  String get gitInstallMacNote =>
      'On macOS, this will trigger the Xcode Command Line Tools installer.';

  @override
  String get envAutoSetup => 'Auto Setup';

  @override
  String get envRestartRequired => 'Restart Required';

  @override
  String get envRestartMessage =>
      'WSL has been installed. Please restart your computer, then run Auto Setup again to continue installing Docker.';

  @override
  String get envRestartNow => 'Restart Now';

  @override
  String get projectInfo => 'Project Info';

  @override
  String get projectInfoDomain => 'Domain';

  @override
  String get projectInfoNginxNotSetup => 'Not configured';

  @override
  String get projectInfoDbName => 'Database Name';

  @override
  String get projectInfoDbNameHint => 'e.g. mydb';

  @override
  String get createDatabase => 'Create Database';

  @override
  String get creatingDatabase => 'Creating...';

  @override
  String dbCreated(String name) {
    return 'Database \"$name\" created successfully!';
  }

  @override
  String dbFailed(String error) {
    return 'Failed to create database: $error';
  }

  @override
  String get noPostgresContainer => 'No PostgreSQL Docker container running';

  @override
  String get dbHostNotSet =>
      'odoo.conf has no db_host, so Odoo looks for a PostgreSQL installed on this machine, not a Docker container. To use the container, set db_host = localhost.';

  @override
  String dbOnOtherServer(String name, int port) {
    return 'Port $port leads to another PostgreSQL server than the Docker container, and it already has a database \"$name\" with data. That one was not touched; the one in the container stays empty. Stop the other server (or SSH tunnel), or give the container another port.';
  }

  @override
  String dbOdooCannotOpen(String error) {
    return 'The database was not initialized, because Odoo\'s Python could not open it with the settings in odoo.conf: $error. Check the user and password, and that no other PostgreSQL uses the same port.';
  }

  @override
  String get dbNameInvalid =>
      'Use only letters without accents, digits, \"_\", \"-\" and \".\" in a database name (63 characters at most, not starting with \"-\" or \".\").';

  @override
  String get odooConfDbFixedByLaunchJson =>
      'odoo.conf was updated, but .vscode/launch.json sets the database (-d or --db-filter) and wins over it';

  @override
  String get noDatabases => 'This PostgreSQL server has no database yet';

  @override
  String noPostgresContainerOnPort(int port) {
    return 'No running PostgreSQL Docker container on port $port, the db_port of this project';
  }

  @override
  String dbHostRemote(String host) {
    return 'The database server of this project is on $host. The app can only manage databases in a Docker container on this machine.';
  }

  @override
  String dbExistsNotEmpty(String name) {
    return 'Database \"$name\" already holds data. Nothing was changed: initializing it again would overwrite settings and the admin password. Choose it with \"Select Database\", or enter another name.';
  }

  @override
  String get odooConfDbLineMissing =>
      'odoo.conf was not changed: it has no db_name or dbfilter line';

  @override
  String get odooConfDbOutsideProject =>
      'odoo.conf was not changed: the server uses one outside the project folder. Set db_name there by hand.';

  @override
  String odooConfReadFailed(String error) {
    return 'Cannot read the ports in odoo.conf: $error';
  }

  @override
  String listDatabasesFailed(String error) {
    return 'Cannot list databases: $error';
  }

  @override
  String get saved => 'Saved';

  @override
  String get gitSettingsTitle => 'GitHub Configuration';

  @override
  String get gitSettingsDescription =>
      'Token and organization for git-repositories script (used in Odoo projects)';

  @override
  String get gitToken => 'GitHub Token';

  @override
  String get gitOrg => 'Organization';

  @override
  String get gitOrgHint => 'e.g. my-org';

  @override
  String workspaceViewTitle(String name) {
    return 'Workspace — $name';
  }

  @override
  String get workspaceView => 'Workspace View';

  @override
  String get workspaceViewScanning => 'Scanning repositories...';

  @override
  String get workspaceViewNoRepos => 'No git repositories found in addons/';

  @override
  String workspaceViewRepoCount(int count) {
    return '$count repositories';
  }

  @override
  String get workspaceViewPullAll => 'Pull All';

  @override
  String get workspaceViewPullSelected => 'Pull Selected';

  @override
  String get workspaceViewCommitPush => 'Commit & Push';

  @override
  String get workspaceViewCommitOnly => 'Commit Only';

  @override
  String get workspaceViewSwitchBranch => 'Switch Branch';

  @override
  String get workspaceViewPublishBranch => 'Publish Branch';

  @override
  String get workspaceViewPushSelected => 'Push Selected';

  @override
  String workspaceViewChanged(int count) {
    return '$count changed';
  }

  @override
  String workspaceViewBehind(int count) {
    return '$count behind';
  }

  @override
  String workspaceViewAhead(int count) {
    return '$count ahead';
  }

  @override
  String get workspaceViewNewBranch => 'New branch name';

  @override
  String get workspaceViewCreateBranch => 'Create Branch';

  @override
  String get workspaceViewFetching => 'Fetching...';

  @override
  String get workspaceViewPulling => 'Pulling...';

  @override
  String get workspaceViewPushing => 'Pushing...';

  @override
  String get workspaceViewSwitching => 'Switching...';

  @override
  String get closeBehavior => 'Close behavior';

  @override
  String get closeBehaviorExit => 'Exit app';

  @override
  String get closeBehaviorTray => 'Minimize to system tray';

  @override
  String get newWindow => 'New Window';

  @override
  String get quitAll => 'Quit All';

  @override
  String get trayShow => 'Show';

  @override
  String get trayQuit => 'Quit';

  @override
  String get gitBranches => 'Git Branches';

  @override
  String get gitBranchLocal => 'Local';

  @override
  String get gitBranchRemote => 'Remote';

  @override
  String get gitBranchPull => 'Pull';

  @override
  String get gitBranchCommit => 'Commit';

  @override
  String get gitBranchPR => 'PR';

  @override
  String get gitBranchCreate => 'Create';

  @override
  String get gitBranchCleanStale => 'Clean stale';

  @override
  String gitBranchPublish(String branch) {
    return 'Publish $branch';
  }

  @override
  String gitBranchPullBranch(String branch) {
    return 'Pull $branch';
  }

  @override
  String get gitBranchMerge => 'Merge';

  @override
  String get gitBranchDeleteBranch => 'Delete branch';

  @override
  String gitBranchChanged(int count) {
    return '$count changed';
  }

  @override
  String gitBranchBehind(int count) {
    return '$count behind';
  }

  @override
  String gitBranchAhead(int count) {
    return '$count ahead';
  }

  @override
  String gitBranchUnpublished(int count) {
    return '$count commit(s) on a branch not published yet';
  }

  @override
  String get gitBranchCreateTitle => 'Create Branch';

  @override
  String get gitBranchBaseBranch => 'Base branch';

  @override
  String get gitBranchNameLabel => 'Branch name';

  @override
  String get gitBranchNameHint => 'feature/my-feature';

  @override
  String get gitBranchDeleteTitle => 'Delete Branch';

  @override
  String gitBranchDeleteConfirm(String branch) {
    return 'Delete local branch \"$branch\"?';
  }

  @override
  String get gitBranchDeleteRemote => 'Also delete on remote';

  @override
  String gitBranchDeleteBlockedByPR(String branch) {
    return 'Cannot delete remote branch \"$branch\" — has open PR. Merge or close the PR first.';
  }

  @override
  String get gitBranchForceDeleteTitle => 'Force Delete?';

  @override
  String gitBranchForceDeleteConfirm(String branch) {
    return 'Branch \"$branch\" is not fully merged. Force delete?';
  }

  @override
  String get gitBranchForceDelete => 'Force Delete';

  @override
  String get gitBranchStaleBranches => 'Stale Branches';

  @override
  String get gitBranchStaleDesc =>
      'These local branches no longer exist on remote:';

  @override
  String gitBranchDeleteCount(int count) {
    return 'Delete $count branch(es)';
  }

  @override
  String gitBranchStaleUnpushed(int count) {
    return '$count commit(s) are on no remote: lost unless another branch has them';
  }

  @override
  String get gitBranchStaleUnknown =>
      'Could not check whether its commits are on a remote';

  @override
  String get gitBranchNoneStale =>
      'No stale branches: apart from the one checked out, every branch that follows a remote branch still has it.';

  @override
  String gitBranchOnlyCopy(int count, String branch) {
    return '$count commit(s) exist only on \"$branch\". Deleting it here and on the remote loses them.';
  }

  @override
  String gitBranchPRUnknown(String branch) {
    return 'Could not check whether \"$branch\" has an open pull request.';
  }

  @override
  String gitBranchCopiesUnknown(String branch, String reason) {
    return 'Could not check whether other branches have the commits of \"$branch\", they may be lost: $reason';
  }

  @override
  String gitBranchFetchFailed(String reason) {
    return 'Could not update from the remote, so what is shown about it may be out of date: $reason';
  }

  @override
  String get gitBranchShallow =>
      'Shallow clone: other branches of the remote are not listed.';

  @override
  String gitMergeInto(String source, String target) {
    return 'Merge $source into $target';
  }

  @override
  String gitMergeIntoCurrentDesc(String current, String source) {
    return 'Update $current with code from $source';
  }

  @override
  String gitMergeIntoTargetDesc(String current, String target) {
    return 'Push code from $current to $target';
  }

  @override
  String prTitle(String name) {
    return 'Pull Request — $name';
  }

  @override
  String get prGhNotInstalled => 'GitHub CLI (gh) is not installed.';

  @override
  String get prGhInstallHint =>
      'Install: brew install gh (macOS)\n         winget install GitHub.cli (Windows)\n         apt install gh (Linux)';

  @override
  String get prGhNoToken => 'GitHub Token not configured';

  @override
  String get prGhNoTokenDesc =>
      'To create pull requests, you need to add a GitHub account\nwith a Personal Access Token in Settings > Git.\n\nThe token needs \'repo\' scope permissions.';

  @override
  String get prGhGoToGitSettings => 'Go to Git Settings';

  @override
  String get prBase => 'Base:';

  @override
  String get prTitleLabel => 'Title';

  @override
  String get prDescriptionLabel => 'Description (optional)';

  @override
  String get prCreateButton => 'Create Pull Request';

  @override
  String get prCreated => 'Created';

  @override
  String get prViewInBrowser => 'View in Browser';

  @override
  String get gitViewOnGithub => 'View on GitHub';

  @override
  String get prNoChanges => 'There are no changes.';

  @override
  String prNoChangesDesc(String base, String current) {
    return '$base is up to date with all commits from $current.';
  }

  @override
  String get prUncommittedTitle => 'Uncommitted changes';

  @override
  String prUncommittedDesc(int count) {
    return '$count file(s) not committed.\nThese changes will NOT be included in the PR.\n\nCommit first, or continue anyway?';
  }

  @override
  String get prCommitFirst => 'Commit first';

  @override
  String get prContinueAnyway => 'Continue anyway';

  @override
  String get setupNginx => 'Setup Nginx';

  @override
  String get push => 'Push';

  @override
  String get publishModules => 'Publish Modules';

  @override
  String get publishModulesDesc =>
      'Create GitHub repos for local modules without git';

  @override
  String get publishModulesNoModules =>
      'All modules in addons/ already have git initialized';

  @override
  String get publishModulesNoOrg =>
      'Git organization not configured. Please edit the project and set the organization first.';

  @override
  String get publishModulesNoToken =>
      'Git token not found. Please configure a git account in Settings > Git.';

  @override
  String get publishModulesScanning => 'Scanning local modules...';

  @override
  String get publishModulesCreating => 'Creating repos...';

  @override
  String publishModulesSuccess(String name) {
    return 'Successfully published $name';
  }

  @override
  String publishModulesFailed(String name, String error) {
    return 'Failed to publish $name: $error';
  }

  @override
  String get publishModulesSelect => 'Select modules to publish';

  @override
  String get publishModulesUnfinished => 'Unfinished: publish it again';

  @override
  String get publishModulesOtherRepo =>
      'this folder already is a git repository of its own';

  @override
  String get publishModulesPublish => 'Publish';

  @override
  String publishModulesCreatingRepo(String name) {
    return 'Creating repo: $name';
  }

  @override
  String get shortcutsTitle => 'Shortcuts';

  @override
  String get shortcutsSubtitle =>
      'Customize keyboard shortcuts for in-app actions.';

  @override
  String get shortcutsChange => 'Change';

  @override
  String get shortcutsReset => 'Reset to default';

  @override
  String get shortcutsResetAll => 'Reset all';

  @override
  String get shortcutsCaptureTitle => 'Set Shortcut';

  @override
  String shortcutsCaptureFor(String action) {
    return 'Press the key combination for \"$action\":';
  }

  @override
  String get shortcutsCaptureHint => 'Press a key combination...';

  @override
  String get shortcutsInvalidHint =>
      'Include at least one modifier key (Ctrl, Cmd, Shift, or Alt).';

  @override
  String get discardSelected => 'Discard Selected';

  @override
  String get discardTitle => 'Discard Changes';

  @override
  String get discardAction => 'Discard';

  @override
  String discardConfirmMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: 'file',
    );
    return 'The following $_temp0 will be discarded:';
  }

  @override
  String get discardWarning => 'This action cannot be undone.';

  @override
  String discardUntrackedWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new files',
      one: '1 new file',
    );
    return '$_temp0 will be permanently deleted from disk.';
  }

  @override
  String discardFolderWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new folders',
      one: '1 new folder',
    );
    return '$_temp0 will be permanently deleted with everything inside, except ignored files.';
  }

  @override
  String errorPrefix(String error) {
    return 'Error: $error';
  }

  @override
  String updateUpToDate(String version) {
    return 'v$version — up to date';
  }

  @override
  String get selectDatabase => 'Select Database';

  @override
  String get databaseSection => 'Database';

  @override
  String get importDatabase => 'Import Database';

  @override
  String get gitRepositoriesSection => 'Git Repositories';

  @override
  String get noGitAccountsConfigured =>
      'No Git accounts configured. Add in Settings > Git.';

  @override
  String get entryMissing =>
      'This item is no longer in the list, so the change was not saved. Another window may have removed it.';

  @override
  String get entryConfigUnreadable =>
      'The app cannot read its config file, so the change was not saved.';

  @override
  String nginxAlreadyLinked(String subdomain) {
    return 'Another window has already linked this item to the subdomain \"$subdomain\", so nothing was changed.';
  }

  @override
  String folderTaken(String path) {
    return '$path already exists and is not empty, so nothing was changed.';
  }

  @override
  String folderTakenUse(String action) {
    return 'To use that folder, close this dialog and choose \"$action\".';
  }

  @override
  String get folderTakenOtherName =>
      'Enter another name or choose another folder.';

  @override
  String get folderTakenPostgres =>
      'If it is a PostgreSQL project, start it with \"docker compose up -d\" in that folder. Otherwise choose another base directory.';

  @override
  String postgresStartFailed(String path, String error) {
    return 'The files were created in $path, but the container did not start: $error';
  }

  @override
  String get postgresStartRetry =>
      'Fix the cause, change the port if needed, then create again.';

  @override
  String postgresActionFailed(String error) {
    return 'PostgreSQL command failed: $error';
  }

  @override
  String get folderNameInvalid => 'Enter a folder name without / or \\.';

  @override
  String folderKept(String path) {
    return '$path was kept, because the app cannot tell whether the project was saved.';
  }

  @override
  String postgresDockerUnreachable(String error) {
    return 'Docker did not answer, so nothing was created: $error';
  }

  @override
  String postgresContainerExists(String name, String folder) {
    return 'Nothing was created, because it would replace the existing container \"$name\" (folder: $folder). Start that container instead, or remove it first if you no longer need it.';
  }

  @override
  String venvNotDeletedNoVenv(String path) {
    return 'Not deleted: $path is not a virtual environment (it has no pyvenv.cfg).';
  }

  @override
  String venvNotDeleted(String path, String entries) {
    return 'Not deleted: $path also holds files that are not part of the virtual environment: $entries';
  }

  @override
  String venvScanFailed(String error) {
    return 'Scan failed: $error';
  }

  @override
  String nginxFolderNotDeleted(String path) {
    return 'Nothing was deleted and the settings were kept: $path does not hold both nginx.conf and conf.d.';
  }

  @override
  String nginxLeftBehind(String domain) {
    return 'Nginx was already set up for $domain and stays in place.';
  }

  @override
  String get entryPathTaken =>
      'This folder is already in the list, so nothing was changed.';

  @override
  String get gitAccountNameTaken => 'Another account already has this name.';

  @override
  String get gitAccountMissing =>
      'This account is no longer in the config file, so nothing was changed. Another window may have removed or renamed it.';

  @override
  String get gitAccountsUnreadable =>
      'The app cannot read \"gitAccounts\" in its config file odoo_auto_config.json. Your accounts are still in that file. Correct it there; until then accounts cannot be changed here.';

  @override
  String get demoData => 'Demo data';

  @override
  String clonedAndAdded(String name) {
    return 'Cloned and added \"$name\"';
  }

  @override
  String clonedIntoWorkspace(String repo, String key) {
    return 'Cloned \"$repo\" into \"$key\"';
  }

  @override
  String get runOdooServer => 'Run Odoo server & open browser';

  @override
  String odooServerTitle(String name) {
    return 'Odoo Server — $name';
  }

  @override
  String get odooLaunchConfigMissing =>
      'Could not find the Python interpreter or odoo-bin. Check .vscode/launch.json.';

  @override
  String get serverStatusStarting => 'Starting…';

  @override
  String get serverStatusRunning => 'Running';

  @override
  String get serverStatusStopped => 'Stopped';

  @override
  String get serverStatusError => 'Error';

  @override
  String get serverStatusIdle => 'Idle';

  @override
  String get stopServer => 'Stop';

  @override
  String get restartServer => 'Restart';

  @override
  String get clearLogs => 'Clear';
}
