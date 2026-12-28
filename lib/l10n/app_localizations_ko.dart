// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String get appTitle => 'Workspace Configuration';

  @override
  String get navOdooProjects => 'Odoo 프로젝트';

  @override
  String get navProfiles => '프로필';

  @override
  String get navPythonCheck => 'Python 확인';

  @override
  String get navVenvManager => 'Venv 관리';

  @override
  String get navVscodeConfig => 'VSCode 설정';

  @override
  String get navSettings => '설정';

  @override
  String get cancel => '취소';

  @override
  String get general => '일반';

  @override
  String get cloneOdooSource => 'Odoo 클론';

  @override
  String get cloneOdooTitle => 'Odoo 소스 클론';

  @override
  String get cloneOdooSubtitle => '개발을 위해 GitHub에서 Odoo 소스 코드를 클론합니다.';

  @override
  String get cloneOdooFolder => '폴더 이름';

  @override
  String get shallowClone => '얕은 클론 (--depth 1, 빠른 다운로드)';

  @override
  String get cloning => '클론 중...';

  @override
  String get delete => '삭제';

  @override
  String get save => '저장';

  @override
  String get create => '생성';

  @override
  String get edit => '편집';

  @override
  String get import_ => '가져오기';

  @override
  String get close => '닫기';

  @override
  String updateAvailable(String current, String latest) {
    return '업데이트 가능: $current → $latest';
  }

  @override
  String get updateNow => '지금 업데이트';

  @override
  String get dismiss => '무시';

  @override
  String configUnreadableInPlace(String path) {
    return '앱이 설정 파일을 읽을 수 없어 프로젝트와 설정이 표시되지 않습니다. 데이터는 $path에 그대로 있습니다. 이 파일을 수정하면(올바른 JSON, UTF-8, 원래 구조) 앱이 자동으로 다시 불러옵니다. 수정하기 전에 앱에서 무언가를 변경하면 파일 이름이 .corrupt 사본으로 바뀝니다.';
  }

  @override
  String configUnreadableMovedAside(String path, String name) {
    return '앱이 설정 파일을 읽을 수 없어 새 파일을 만들었습니다. 이전 데이터는 $path에 있습니다. 복구하려면 폴더를 열어 이 파일을 수정하고(올바른 JSON, UTF-8, 원래 구조) 모든 앱 창을 닫은 다음, 새로 만들어진 $name 파일을 삭제하고 수정한 파일의 이름을 다음과 같이 바꾸세요: $name. 그 이후의 변경 사항은 사라집니다. 이전 파일에는 토큰과 비밀번호가 들어 있으므로 필요 없으면 삭제하세요.';
  }

  @override
  String configSaveFailed(String error) {
    return '마지막 변경 사항이 설정 파일에 저장되지 않았습니다. 앱 화면에는 아직 표시될 수 있습니다. 원인을 해결한 후 다시 변경하세요. $error';
  }

  @override
  String get userManual => '사용 설명서';

  @override
  String get updateDownloadFailed => '업데이트 다운로드에 실패했습니다. 다시 시도해 주세요.';

  @override
  String get updateInstallFailed => '업데이트 설치에 실패했습니다. 다시 시도해 주세요.';

  @override
  String get updateCheckFailed => '업데이트를 확인할 수 없습니다. 네트워크를 확인한 후 다시 시도하세요.';

  @override
  String updateConfirm(String version) {
    return '버전 $version을(를) 다운로드합니다. 그런 다음 이 앱의 모든 창이 닫히고, 앱에서 시작한 Odoo 서버가 중지된 후 앱이 다시 열립니다. 먼저 모든 창에서 진행 중인 작업(설치, 데이터베이스 복원)을 완료하거나 취소하세요.';
  }

  @override
  String updateConfirmPortable(String version) {
    return '버전 $version을(를) 다운로드합니다. 그런 다음 이 앱의 모든 창이 닫히고 앱에서 시작한 Odoo 서버가 중지됩니다. 몇 초 기다린 후 앱을 직접 다시 여세요. 먼저 모든 창에서 진행 중인 작업(설치, 데이터베이스 복원)을 완료하거나 취소하세요.';
  }

  @override
  String get updateOpenReleasePage => '다운로드 페이지 열기';

  @override
  String get install => '설치';

  @override
  String get refresh => '새로고침';

  @override
  String get rescan => '재검색';

  @override
  String get rename => '이름 변경';

  @override
  String get browse => '찾아보기...';

  @override
  String get settingsTitle => '설정';

  @override
  String get settingsSubtitle => '테마 및 외관을 사용자 정의합니다.';

  @override
  String get themeMode => '테마 모드';

  @override
  String get themeSystem => '시스템';

  @override
  String get themeLight => '밝게';

  @override
  String get themeDark => '어둡게';

  @override
  String get accentColor => '강조 색상';

  @override
  String get preview => '미리보기';

  @override
  String get filledButton => '채움 버튼';

  @override
  String get tonalButton => '톤 버튼';

  @override
  String get outlined => '윤곽선';

  @override
  String get language => '언어';

  @override
  String get projectsTitle => 'Odoo 프로젝트';

  @override
  String get projectsSubtitle =>
      '빠른 접근이 가능한 모든 Odoo 프로젝트. 기존 프로젝트를 가져오거나 새로 만드세요.';

  @override
  String get projectsSearchHint => '이름, 경로, 라벨, 포트로 검색...';

  @override
  String get projectsEmpty => '프로젝트가 없습니다. 빠른 생성 또는 가져오기를 사용하세요.';

  @override
  String get projectsNoMatch => '검색 결과가 없습니다.';

  @override
  String projectHttpPort(int port) {
    return 'HTTP: $port';
  }

  @override
  String projectLpPort(int port) {
    return 'LP: $port';
  }

  @override
  String get openInVscode => 'VSCode에서 열기';

  @override
  String get openInVisualStudio => 'Visual Studio에서 열기';

  @override
  String get noSlnFileFound => '프로젝트 디렉토리에 .sln 파일이 없습니다';

  @override
  String get selectSlnFile => '솔루션 파일 선택';

  @override
  String get couldNotOpenVisualStudio => 'Visual Studio를 열 수 없습니다';

  @override
  String get gitPull => 'Git Pull';

  @override
  String get gitFetchFailed =>
      'Fetch 실패 — 원격 상태가 최신이 아닐 수 있습니다. 네트워크/자격 증명을 확인 후 다시 시도하세요.';

  @override
  String gitPullTitle(String name) {
    return 'Git Pull — $name';
  }

  @override
  String get gitPullNoScript =>
      '프로젝트 디렉토리에 git-repositories 스크립트가 없습니다 (.sh 또는 .ps1)';

  @override
  String get gitPullRunning => '실행 중...';

  @override
  String get gitPullDone => '완료!';

  @override
  String gitPullFailed(int code) {
    return '스크립트가 종료 코드 $code(으)로 실패했습니다';
  }

  @override
  String get gitPullNotARepo => '이 프로젝트는 git 저장소가 아닙니다';

  @override
  String get gitPullRebase => 'Pull (rebase)';

  @override
  String get gitPullRebaseAndPush => 'Pull (rebase) 후 push';

  @override
  String get gitDivergedHint =>
      '로컬과 원격 브랜치가 갈라졌습니다. Pull (rebase)는 로컬 커밋을 원격 커밋 위에 다시 올립니다.';

  @override
  String get gitPushBehindHint =>
      '원격에 아직 받지 않은 커밋이 있습니다. Pull (rebase) 후 push는 먼저 받아온 뒤 다시 push합니다.';

  @override
  String get gitPullRebaseAborted =>
      'Rebase 중 충돌이 발생하여 취소되었습니다 — 저장소는 이전 상태로 돌아갔습니다. 터미널에서 직접 해결하세요.';

  @override
  String get gitPullRebaseStashConflict =>
      'Rebase는 완료되었지만 커밋하지 않은 변경 사항이 새 커밋과 충돌했습니다. 변경 사항은 `git stash list`(autostash)에도 보관되어 있습니다. 커밋하기 전에 충돌한 파일을 해결하세요.';

  @override
  String get gitPullRebaseStuck =>
      'Rebase가 중단되었고 취소할 수 없습니다 — 저장소가 아직 rebase 중입니다. 터미널에서 `git rebase --abort`를 실행하세요.';

  @override
  String get gitPullRebaseRefused =>
      '이 저장소에서 이미 rebase, merge, cherry-pick 또는 revert가 진행 중입니다. 먼저 터미널에서 완료하거나 취소하세요.';

  @override
  String gitHeadOtherBranch(String actual, String expected) {
    return '아무 작업도 하지 않았습니다. 이 저장소는 현재 \"$expected\" 브랜치가 아니라 \"$actual\" 브랜치에 있습니다. 앱 밖에서 전환되었을 수 있습니다. 브랜치를 확인한 후 다시 시도하세요.';
  }

  @override
  String get gitHeadDetached =>
      '아무 작업도 하지 않았습니다. 이 저장소는 어떤 브랜치에도 있지 않습니다(detached HEAD). 먼저 브랜치로 전환하세요.';

  @override
  String get gitSelectivePull => '선택 Pull';

  @override
  String gitSelectivePullTitle(String name) {
    return '선택 Pull — $name';
  }

  @override
  String get gitSearchRepo => '저장소 검색...';

  @override
  String gitSelectedRepos(int count) {
    return '선택된 저장소 ($count개)';
  }

  @override
  String get gitNoReposFound => 'addons/에서 git 저장소를 찾을 수 없습니다';

  @override
  String get gitClearList => '목록 지우기';

  @override
  String get gitPullSelected => '선택 항목 Pull';

  @override
  String get gitCommit => 'Git Commit';

  @override
  String gitCommitTitle(String name) {
    return 'Git Commit — $name';
  }

  @override
  String get gitCommitMessage => '커밋 메시지';

  @override
  String get gitCommitMessageHint => '변경 사항을 설명하세요...';

  @override
  String get gitCommitNoChanges => '커밋할 변경 사항이 없습니다';

  @override
  String get gitCommitDone => '커밋 성공!';

  @override
  String gitCommitAlreadyDone(String name) {
    return '$name: 이 창에서 이미 처리되었습니다. 새 변경 사항을 커밋하려면 이 대화 상자를 다시 여세요.';
  }

  @override
  String gitCommitFailed(int code) {
    return '커밋이 종료 코드 $code(으)로 실패했습니다';
  }

  @override
  String gitCommitConflicts(String files) {
    return '커밋하지 않았습니다. 충돌이 남아 있는 파일: $files. 충돌을 해결하고 선택하거나 터미널에서 git add를 실행하세요.';
  }

  @override
  String gitCommitPartialMerge(String files) {
    return '커밋하지 않았습니다. 병합이 진행 중이라 전체만 커밋할 수 있습니다. 스테이지되었지만 선택되지 않은 파일: $files. 함께 선택하거나 스테이지를 해제하세요.';
  }

  @override
  String gitCommitBlocked(String files) {
    return '커밋하지 않았습니다. 새 항목이 자리를 차지했으므로 다음 삭제도 함께 커밋해야 합니다: $files. 함께 선택하세요.';
  }

  @override
  String gitCommitLeftOut(String files) {
    return '이 커밋에 포함되지 않음: $files';
  }

  @override
  String gitCommitOutdated(String files) {
    return '커밋하지 않았습니다. 목록을 읽은 후 변경된 파일: $files. 목록을 새로고침하세요.';
  }

  @override
  String gitCommitNestedRepo(String path) {
    return '$path 안에 다른 git 저장소가 있어 제외했습니다.';
  }

  @override
  String get gitCommitAndPush => '커밋 & 푸시';

  @override
  String get gitCommitOnly => '커밋';

  @override
  String get gitPushAfterCommit => '커밋 후 푸시';

  @override
  String gitPushTitle(String name) {
    return 'Git Push — $name';
  }

  @override
  String get gitPushDone => '푸시 완료!';

  @override
  String gitPushFailed(int code) {
    return '푸시 실패 (exit code $code)';
  }

  @override
  String get gitSelectAll => '모두 선택';

  @override
  String get gitDeselectAll => '모두 해제';

  @override
  String gitStagedFiles(int count) {
    return '$count개 파일 선택됨';
  }

  @override
  String get gitNoReposWithChanges => '변경 사항이 있는 저장소가 없습니다';

  @override
  String get openFolder => '폴더 열기';

  @override
  String get openInTerminal => '터미널에서 열기';

  @override
  String get openInBrowser => '브라우저에서 열기';

  @override
  String get back => '뒤로';

  @override
  String get forward => '앞으로';

  @override
  String get removeFromList => '목록에서 제거';

  @override
  String get deleteProjectTitle => '프로젝트 삭제?';

  @override
  String deleteProjectConfirm(String name) {
    return '목록에서 \"$name\"을(를) 제거하시겠습니까?';
  }

  @override
  String get alsoDeleteFromDisk => '디스크에서 프로젝트 디렉토리도 삭제';

  @override
  String deletedPath(String path) {
    return '삭제됨: $path';
  }

  @override
  String failedToDelete(String error) {
    return '삭제 실패: $error';
  }

  @override
  String couldNotOpen(String path) {
    return '열 수 없음: $path';
  }

  @override
  String get couldNotOpenVscode => 'VSCode를 열 수 없습니다';

  @override
  String get couldNotOpenTerminal => '터미널을 열 수 없습니다';

  @override
  String get editProject => '프로젝트 편집';

  @override
  String get importExistingProject => '기존 프로젝트 가져오기';

  @override
  String get projectDirectory => '프로젝트 디렉토리';

  @override
  String get browseToSelect => '선택하려면 찾아보기...';

  @override
  String get portsAutoDetected => 'odoo.conf에서 포트 자동 감지됨';

  @override
  String get projectName => '프로젝트 이름';

  @override
  String get descriptionOptional => '설명 (선택사항)';

  @override
  String get descriptionHint => '예: 고객 X를 위한 폴란드 세금 프로젝트';

  @override
  String get httpPort => 'HTTP 포트';

  @override
  String get longpollingPort => 'Longpolling 포트';

  @override
  String get selectProjectDirectory => '기존 Odoo 프로젝트 디렉토리 선택';

  @override
  String get quickCreateTitle => '빠른 생성';

  @override
  String get noProfilesFound => '프로필이 없습니다. 먼저 프로필을 만드세요.';

  @override
  String get profile => '프로필';

  @override
  String get baseDirectory => '기본 디렉토리';

  @override
  String get projectNameHint => '예: my_odoo_project';

  @override
  String get portsMustBeDifferent => 'HTTP와 longpolling 포트는 달라야 합니다';

  @override
  String get creating => '생성 중...';

  @override
  String get createProject => '프로젝트 생성';

  @override
  String get done => '완료!';

  @override
  String get profilesTitle => '프로필';

  @override
  String get newProfile => '새 프로필';

  @override
  String get profilesSubtitle => '빠른 프로젝트 생성을 위해 venv + odoo-bin 설정을 저장하세요.';

  @override
  String get profilesEmpty => '프로필이 없습니다. 하나를 만들어 시작하세요.';

  @override
  String get deleteProfileTitle => '프로필 삭제?';

  @override
  String deleteProfileConfirm(String name) {
    return '\"$name\"을(를) 삭제하시겠습니까?';
  }

  @override
  String get editProfile => '프로필 편집';

  @override
  String get profileName => '프로필 이름';

  @override
  String get profileNameHint => '예: Odoo 17';

  @override
  String get virtualEnvironment => '가상 환경';

  @override
  String get selectVenv => 'venv 선택';

  @override
  String get odooBinPath => 'odoo-bin 경로';

  @override
  String get odooBinPathHint => '/path/to/odoo/odoo-bin';

  @override
  String get selectOdooBin => 'odoo-bin 선택';

  @override
  String get odooSourceDirectory => 'Odoo 소스 코드 디렉토리';

  @override
  String get odooSourceHint => '/path/to/odoo (심볼릭 링크 생성)';

  @override
  String get selectOdooSourceDirectory => 'Odoo 소스 코드 디렉토리 선택';

  @override
  String get odooVersion => 'Odoo 버전';

  @override
  String odooVersionLabel(String version) {
    return 'Odoo $version';
  }

  @override
  String get databaseConnection => '데이터베이스 연결';

  @override
  String get host => '호스트';

  @override
  String get port => '포트';

  @override
  String get user => '사용자';

  @override
  String get password => '비밀번호';

  @override
  String get passwordHint => '비워두면 자동 생성';

  @override
  String get sslMode => 'SSL 모드';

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
  String get pythonCheckTitle => 'Python 구성 확인';

  @override
  String get pythonCheckSubtitle => '설치된 Python 버전, pip 및 venv 모듈 가용성을 감지합니다.';

  @override
  String get scanningPython => 'Python 설치를 검색 중...';

  @override
  String get error => '오류';

  @override
  String get noPythonFound => 'Python을 찾을 수 없음';

  @override
  String get noPythonFoundSubtitle =>
      'Python 설치가 감지되지 않았습니다. Python 3.8+를 설치하세요.';

  @override
  String pythonVersion(String version) {
    return 'Python $version';
  }

  @override
  String pathLabel(String path) {
    return '경로: $path';
  }

  @override
  String pipVersion(String version) {
    return 'pip $version';
  }

  @override
  String get venvModule => 'venv 모듈';

  @override
  String get venvTitle => '가상 환경';

  @override
  String get registered => '등록됨';

  @override
  String get scan => '검색';

  @override
  String get createNew => '새로 만들기';

  @override
  String get venvRegisteredSubtitle => '빠른 접근을 위해 저장된 가상 환경.';

  @override
  String get noRegisteredVenvs => '등록된 venv 없음';

  @override
  String get noRegisteredVenvsSubtitle => '새 venv를 만들거나 기존 venv를 검색하여 등록하세요.';

  @override
  String get scanSubtitle => '디렉토리를 검색하여 기존 가상 환경을 찾습니다.';

  @override
  String get scanDirectory => '검색 디렉토리';

  @override
  String get scanning => '검색 중...';

  @override
  String get scanningVenvs => '가상 환경을 검색 중...';

  @override
  String get noVenvsFound => '가상 환경을 찾을 수 없음';

  @override
  String get noVenvsFoundSubtitle => '다른 디렉토리를 검색하거나 깊이를 늘려보세요.';

  @override
  String get registerThisVenv => '이 venv 등록';

  @override
  String get registeredChip => '등록됨';

  @override
  String get listInstalledPackages => '설치된 패키지 목록';

  @override
  String get pipInstallPackage => 'pip install 패키지';

  @override
  String get installRequirements => 'requirements.txt 설치';

  @override
  String get valid => '유효';

  @override
  String get broken => '손상됨';

  @override
  String get deleteVenvTitle => '가상 환경 삭제?';

  @override
  String deleteVenvConfirm(String name) {
    return '등록 목록에서 \"$name\"을(를) 제거하시겠습니까?';
  }

  @override
  String get alsoDeleteVenvFromDisk => '디스크에서 venv 디렉토리도 삭제';

  @override
  String registeredVenv(String name) {
    return '등록됨: $name';
  }

  @override
  String get filePNotFound => '파일을 찾을 수 없음';

  @override
  String get renameVenv => 'venv 이름 변경';

  @override
  String get labelField => '라벨';

  @override
  String get labelHint => '예: Odoo 17 Production';

  @override
  String get createVenvSubtitle => 'Odoo 프로젝트를 위한 Python 가상 환경을 만듭니다.';

  @override
  String get pythonVersionLabel => 'Python 버전';

  @override
  String pythonVersionDetail(String version, String path) {
    return 'Python $version ($path)';
  }

  @override
  String get noPythonWithVenv => 'venv를 지원하는 Python을 찾을 수 없음';

  @override
  String get targetDirectory => '대상 디렉토리';

  @override
  String get venvName => '가상 환경 이름';

  @override
  String get venvNameHint => 'venv';

  @override
  String get createVenv => 'Venv 생성';

  @override
  String get installedPackages => '설치된 패키지';

  @override
  String packagesCount(int count) {
    return '$count개 패키지';
  }

  @override
  String get searchPackages => '패키지 검색...';

  @override
  String errorLabel(String error) {
    return '오류: $error';
  }

  @override
  String get packageHeader => '패키지';

  @override
  String get versionHeader => '버전';

  @override
  String get noPackagesFound => '패키지를 찾을 수 없습니다.';

  @override
  String installPackagesTitle(String name) {
    return '패키지 설치 — $name';
  }

  @override
  String get packagesField => '패키지';

  @override
  String get packagesFieldHint => '예: requests paramiko flask>=2.0';

  @override
  String get outputPlaceholder => '결과가 여기에 표시됩니다...';

  @override
  String get vscodeConfigTitle => 'VSCode 설정';

  @override
  String get vscodeConfigSubtitle => 'Odoo 디버그를 위한 .vscode/launch.json을 생성합니다.';

  @override
  String get configurationName => '설정 이름';

  @override
  String get configurationNameHint => '예: Debug Polish Tax Odoo';

  @override
  String get projectDirectoryVscode => '프로젝트 디렉토리 (.vscode/가 생성될 위치)';

  @override
  String get noRegisteredVenvsHint => '등록된 venv 없음';

  @override
  String get generating => '생성 중...';

  @override
  String get generateLaunchJson => 'launch.json 생성';

  @override
  String get previewLabel => '미리보기:';

  @override
  String get folderStructureTitle => '폴더 구조 생성';

  @override
  String get folderStructureSubtitle => '표준 Odoo 개발 프로젝트 구조를 만듭니다.';

  @override
  String get generateStructure => '구조 생성';

  @override
  String get addons => 'addons';

  @override
  String get thirdPartyAddons => 'third_party_addons';

  @override
  String get config => 'config';

  @override
  String get venv => 'venv';

  @override
  String get noOutputYet => '아직 출력이 없습니다...';

  @override
  String get colorOdooPurple => '오두 퍼플';

  @override
  String get colorBlue => '파랑';

  @override
  String get colorTeal => '틸';

  @override
  String get colorGreen => '초록';

  @override
  String get colorOrange => '주황';

  @override
  String get colorRed => '빨강';

  @override
  String get colorPink => '분홍';

  @override
  String get colorIndigo => '남색';

  @override
  String get colorCyan => '시안';

  @override
  String get colorDeepPurple => '짙은 보라';

  @override
  String get colorAmber => '호박색';

  @override
  String get colorBrown => '갈색';

  @override
  String get installPython => 'Python 설치';

  @override
  String get installPythonTitle => 'Python 설치';

  @override
  String get installPythonSubtitle => '시스템 패키지 관리자를 사용하여 설치할 Python 버전을 선택하세요.';

  @override
  String get selectVersion => '버전 선택';

  @override
  String get installing => '설치 중...';

  @override
  String get installComplete => '설치 완료! 재검색 중...';

  @override
  String get installFailed => '설치 실패. 로그를 확인하세요.';

  @override
  String get uninstallPython => 'Python 제거';

  @override
  String uninstallPythonConfirm(String version) {
    return 'Python $version을(를) 제거하시겠습니까?';
  }

  @override
  String get uninstalling => '제거 중...';

  @override
  String get symlinkErrorTitle => '심볼릭 링크를 만들 수 없습니다';

  @override
  String get symlinkErrorDesc =>
      'Windows에서 심볼릭 링크를 만들려면 개발자 모드를 활성화해야 합니다. 프로젝트가 생성되지 않았습니다.';

  @override
  String get symlinkErrorSteps => '개발자 모드 활성화 방법:';

  @override
  String get symlinkErrorStep1 => '1. Windows 설정 열기 (Win + I)';

  @override
  String get symlinkErrorStep2 => '2. 시스템 > 개발자용으로 이동';

  @override
  String get symlinkErrorStep3 => '3. 개발자 모드 켜기';

  @override
  String get symlinkErrorStep4 => '4. 돌아와서 다시 시도';

  @override
  String get symlinkErrorRetry => '개발자 모드를 활성화한 후 프로젝트를 다시 만들어 보세요.';

  @override
  String get packageManagerNotFound => '패키지 관리자를 찾을 수 없음';

  @override
  String get packageManagerNotFoundWindows =>
      'Python을 설치하려면 winget이 필요합니다. Microsoft Store에서 App Installer를 설치하세요.';

  @override
  String get packageManagerNotFoundMac =>
      'Homebrew가 필요합니다. https://brew.sh에서 설치하세요.';

  @override
  String get packageManagerNotFoundLinux =>
      'Python을 설치하려면 apt와 pkexec(polkit)이 필요합니다.';

  @override
  String get navOtherProjects => '기타 프로젝트';

  @override
  String get wsTitle => '기타 프로젝트';

  @override
  String get wsSubtitle => '모든 개발 프로젝트를 관리합니다. 빠른 접근 및 VSCode에서 열기.';

  @override
  String get wsSearchHint => '이름, 경로, 유형으로 검색...';

  @override
  String get wsEmpty => '워크스페이스가 없습니다. 디렉토리를 가져와 시작하세요.';

  @override
  String get wsNoMatch => '검색 결과가 없습니다.';

  @override
  String get wsFilterByType => '유형별 필터';

  @override
  String get wsShowAll => '모두 표시';

  @override
  String get wsDeleteTitle => '워크스페이스 제거?';

  @override
  String wsDeleteConfirm(String name) {
    return '목록에서 \"$name\"을(를) 제거하시겠습니까?';
  }

  @override
  String get wsImport => '워크스페이스 가져오기';

  @override
  String get wsEdit => '워크스페이스 편집';

  @override
  String get wsDirectory => '디렉토리';

  @override
  String get wsSelectDirectory => '워크스페이스 디렉토리 선택';

  @override
  String get wsName => '이름';

  @override
  String get wsType => '유형';

  @override
  String get wsTypeHint => '예: Flutter, React, .NET';

  @override
  String get wsSelectType => '유형 선택';

  @override
  String get wsDescriptionHint => '예: 고객 X 프론트엔드 프로젝트';

  @override
  String get wsizeSmall => '작게';

  @override
  String get wsizeMedium => '보통';

  @override
  String get wsizeLarge => '크게';

  @override
  String get wsViewList => '목록 보기';

  @override
  String get wsViewGrid => '격자 보기';

  @override
  String get favourite => '즐겨찾기 추가';

  @override
  String get unfavourite => '즐겨찾기 제거';

  @override
  String get showFavouritesOnly => '즐겨찾기만';

  @override
  String get showGitPendingOnly => 'Git 변경사항 또는 push 대기 중인 프로젝트';

  @override
  String get showPullPendingOnly => 'pull이 필요한 프로젝트';

  @override
  String pullAllProjects(int count) {
    return '모두 Pull ($count)';
  }

  @override
  String pullAllProjectsTitle(int count) {
    return '모두 Pull — 프로젝트 $count개';
  }

  @override
  String get wsPort => '포트 (선택사항)';

  @override
  String get wsPortHint => '예: 3000, 8080';

  @override
  String get nginxSettings => 'Nginx 리버스 프록시';

  @override
  String get nginxConfDir => 'conf.d 디렉토리';

  @override
  String get nginxConfDirHint => '예: /path/to/conf.d';

  @override
  String get nginxDomainSuffix => '도메인 접미사';

  @override
  String get nginxDomainSuffixHint => '예: .namchamvinhcuu.test';

  @override
  String get nginxContainerName => 'Docker 컨테이너 이름';

  @override
  String get nginxContainerNameHint => '예: nginx';

  @override
  String get nginxSetup => 'Nginx 설정';

  @override
  String get nginxRemove => 'Nginx 제거';

  @override
  String nginxDomain(String domain) {
    return '$domain';
  }

  @override
  String nginxSetupSuccess(String domain) {
    return 'Nginx 설정 완료: $domain';
  }

  @override
  String nginxRemoveSuccess(String domain) {
    return 'Nginx 제거 완료: $domain';
  }

  @override
  String nginxFailed(String error) {
    return 'Nginx 오류: $error';
  }

  @override
  String odooConfUpdateFailed(String error) {
    return 'odoo.conf 업데이트 실패: $error';
  }

  @override
  String odooConfPortLineMissing(String keys) {
    return '포트가 업데이트되지 않았습니다: odoo.conf에 $keys 항목이 없습니다';
  }

  @override
  String odooConfOutsideProject(String path) {
    return '포트가 업데이트되지 않았습니다: 서버가 프로젝트 폴더 밖의 conf를 사용합니다. 직접 수정하세요: $path';
  }

  @override
  String odooPortFixedByLaunchJson(int port) {
    return '서버는 계속 포트 $port을(를) 사용합니다: .vscode/launch.json에 설정되어 있습니다';
  }

  @override
  String nginxNotFullyApplied(String error) {
    return 'Nginx 구성이 변경되었지만 완전히 적용되지 않았습니다: $error';
  }

  @override
  String nginxStillUsed(String domain) {
    return '연결이 해제되었습니다. 다른 프로젝트가 같은 Nginx 구성을 사용하므로 $domain은(는) 계속 실행됩니다.';
  }

  @override
  String nginxConfKept(String file) {
    return '구성 파일이 앱이 만든 내용과 완전히 같지 않아 같은 폴더에 $file(으)로 보관했습니다.';
  }

  @override
  String nginxPortsUnclear(String file, String ports) {
    return '프로젝트에는 새 포트가 적용되었지만 $file에서 어떤 포트를 바꿔야 할지 알 수 없어 파일을 수정하지 않았습니다. 직접 수정한 후 Nginx를 다시 로드하세요. 새 포트: $ports.';
  }

  @override
  String portMismatch(String place, String ports) {
    return '$place의 포트가 아직 $ports입니다. 프로젝트를 편집하고 저장하면 프로젝트의 포트가 적용됩니다.';
  }

  @override
  String get nginxNotConfigured => '설정에서 Nginx를 먼저 구성하세요';

  @override
  String nginxConfirmRemove(String name) {
    return '\"$name\"의 nginx 설정을 제거하시겠습니까?';
  }

  @override
  String get nginxNoPort => 'Nginx를 설정하려면 먼저 포트를 설정하세요';

  @override
  String get nginxSaved => 'Nginx 설정 저장됨';

  @override
  String get nginxSubdomain => '서브도메인';

  @override
  String nginxPreviewDomain(String domain) {
    return '도메인: $domain';
  }

  @override
  String get dockerStatus => 'Docker';

  @override
  String get dockerInstalled => '설치됨';

  @override
  String get dockerNotInstalled => '설치되지 않음';

  @override
  String get dockerRunning => '실행 중';

  @override
  String get dockerStopped => '중지됨';

  @override
  String get startDockerDesktop => 'Docker 시작';

  @override
  String dockerStartDenied(String command) {
    return 'Docker가 실행 중이지만 현재 사용자에게 사용 권한이 없습니다. 터미널에서 다음 명령을 실행한 뒤 로그아웃하고 다시 로그인하세요: $command';
  }

  @override
  String dockerStartFailed(String error) {
    return 'Docker를 시작할 수 없습니다: $error';
  }

  @override
  String get dockerStartNoAnswer => 'Docker를 시작했지만 아직 응답이 없습니다. 잠시 후 다시 확인하세요.';

  @override
  String get envCheckFailed => '확인에 실패하여 설치된 항목을 알 수 없습니다';

  @override
  String get starting => '시작 중...';

  @override
  String get dockerInstall => 'Docker 설치';

  @override
  String get dockerInstallTitle => 'Docker 설치';

  @override
  String get dockerInstallSubtitle =>
      '시스템 패키지 관리자를 사용하여 Docker Desktop을 설치합니다.';

  @override
  String dockerVersion(String version) {
    return '$version';
  }

  @override
  String get dockerOpenDesktop => 'Docker Desktop을 열어 데몬을 시작하세요.';

  @override
  String get nginxInitTitle => 'Nginx 프로젝트 초기화';

  @override
  String get nginxInitSubtitle =>
      'docker-compose, SSL 인증서, 설정이 포함된 nginx 폴더 구조를 생성합니다.';

  @override
  String get nginxInitBaseDir => '기본 디렉토리';

  @override
  String get nginxInitFolderName => '폴더 이름';

  @override
  String get nginxInitDomain => '도메인 (SSL 인증서용)';

  @override
  String get nginxInitDomainHint => '예: namchamvinhcuu.test';

  @override
  String get nginxImport => '기존 가져오기';

  @override
  String get nginxPortCheck => '포트 확인';

  @override
  String nginxPortFree(int port) {
    return '포트 $port 사용 가능';
  }

  @override
  String nginxPortInUse(int port, String process, String pid) {
    return '포트 $port이(가) $process에 의해 사용 중 (PID: $pid)';
  }

  @override
  String nginxPortDocker(int port, String name) {
    return '포트 $port — Docker 컨테이너 \"$name\"';
  }

  @override
  String get nginxDockerRunning => 'Docker nginx 실행 중';

  @override
  String get nginxDockerStopped => 'Docker nginx 중지됨';

  @override
  String get dockerNotInstalledBanner =>
      'Docker가 설치되지 않았습니다. 모든 기능을 사용하려면 Docker를 설치하세요.';

  @override
  String get dockerNotRunningBanner =>
      'Docker 데몬이 실행되지 않았습니다. 모든 기능을 사용하려면 Docker Desktop을 시작하세요.';

  @override
  String get dockerGoToSettings => '설정으로 이동';

  @override
  String get nginxKillProcess => '프로세스 종료';

  @override
  String nginxKillConfirm(String process, String pid, int port) {
    return '포트 $port을(를) 해제하기 위해 $process (PID: $pid)을(를) 종료하시겠습니까?';
  }

  @override
  String nginxKillSuccess(int port) {
    return '프로세스가 종료되었습니다. 포트 $port이(가) 사용 가능합니다.';
  }

  @override
  String nginxKillFailed(String error) {
    return '프로세스 종료 실패: $error';
  }

  @override
  String get nginxLocalDetected => '로컬 nginx 감지됨';

  @override
  String get nginxLocalDisableHint => '로컬 nginx 자동 시작을 비활성화하려면:';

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
  String get nginxInitCreate => '구조 생성';

  @override
  String get nginxDeleteTitle => 'Nginx 설정 삭제?';

  @override
  String get nginxDeleteConfirmText => '앱에서 nginx 설정이 제거됩니다.';

  @override
  String get nginxDeleteAlsoFolder => '디스크에서 nginx 폴더도 삭제';

  @override
  String get nginxDeleted => 'Nginx 설정이 제거되었습니다';

  @override
  String nginxInitSuccess(String path) {
    return '$path에 nginx 프로젝트가 생성되었습니다';
  }

  @override
  String nginxInitFailed(String error) {
    return '실패: $error';
  }

  @override
  String get nginxInitMkcertRequired => 'SSL 인증서 생성에 mkcert가 필요합니다';

  @override
  String get nginxInitMkcertInstall => '아래 버튼을 클릭하여 mkcert를 자동으로 설치하세요.';

  @override
  String get nginxInvalidSubdomain => '소문자, 숫자, 하이픈만 허용됩니다';

  @override
  String get nginxDomainConflict => '이 서브도메인은 이미 사용 중입니다';

  @override
  String get nginxLink => '기존 Nginx 연결';

  @override
  String get nginxLinkSubdomain => '기존 서브도메인';

  @override
  String get nginxLinkHint => '이전에 생성한 conf 선택';

  @override
  String nginxLinked(String domain) {
    return '연결됨: $domain';
  }

  @override
  String nginxPortConflict(int port, String name) {
    return '포트 $port은(는) 이미 \"$name\"에서 프록시 중입니다';
  }

  @override
  String get postgresStatus => 'PostgreSQL Client Tools';

  @override
  String get postgresInstalled => '설치됨';

  @override
  String get postgresNotInstalled => '설치되지 않음';

  @override
  String get postgresRunning => '서버 실행 중';

  @override
  String get postgresStopped => '서버 중지됨';

  @override
  String get postgresInstall => '설치';

  @override
  String get postgresInstallTitle => 'PostgreSQL 클라이언트 도구 설치';

  @override
  String get postgresInstallSubtitle =>
      'PostgreSQL 데이터베이스를 관리하기 위한 클라이언트 도구(psql, pg_dump, pg_restore, createdb, dropdb)를 설치합니다.';

  @override
  String get postgresClientTools => '클라이언트 도구';

  @override
  String get postgresClientNote =>
      '선택 사항 — 수동 데이터베이스 작업을 위한 클라이언트 도구(psql, pg_dump...). PostgreSQL Docker를 사용하면 Odoo가 직접 연결하고 도구가 컨테이너 내부에서 사용 가능하므로 필수가 아닙니다.';

  @override
  String get postgresToolAvailable => '사용 가능';

  @override
  String get postgresToolMissing => '없음';

  @override
  String get postgresServerStatus => '서버 상태';

  @override
  String get postgresNoServer => 'PostgreSQL 서버가 감지되지 않았습니다 (로컬 또는 Docker)';

  @override
  String get postgresContainer => '컨테이너';

  @override
  String get postgresImage => '이미지';

  @override
  String get postgresService => '서비스';

  @override
  String get postgresPort => '포트';

  @override
  String get postgresReady => '연결 수락 중';

  @override
  String get postgresNotReady => '응답 없음';

  @override
  String get postgresContainerRunning => '실행 중';

  @override
  String get postgresContainerStopped => '중지됨';

  @override
  String get postgresSetupDocker => 'PostgreSQL Docker 설정';

  @override
  String get postgresSetupTitle => 'PostgreSQL Docker 설정';

  @override
  String get postgresSetupSubtitle =>
      'docker-compose로 PostgreSQL Docker 프로젝트를 생성합니다.';

  @override
  String get postgresSetupBaseDir => '기본 디렉토리';

  @override
  String get postgresSetupFolderName => '폴더 이름';

  @override
  String get postgresSetupContainerName => '컨테이너 이름';

  @override
  String get postgresSetupImage => 'Docker 이미지';

  @override
  String get postgresSetupUser => 'DB 사용자';

  @override
  String get postgresSetupPassword => 'DB 비밀번호';

  @override
  String get postgresSetupDbName => '기본 데이터베이스';

  @override
  String get postgresSetupPort => '호스트 포트';

  @override
  String get postgresSetupNetwork => 'Docker 네트워크';

  @override
  String postgresSetupSuccess(String path) {
    return '$path에 PostgreSQL Docker 프로젝트가 생성되었습니다';
  }

  @override
  String get importPython => 'Python 가져오기';

  @override
  String get importPythonTitle => 'Python 실행 파일 선택';

  @override
  String get importPythonFilter => 'Python 실행 파일|python3*;python*;python.exe';

  @override
  String get importPythonInvalid => '유효한 Python 실행 파일이 아닙니다';

  @override
  String get importPythonDuplicate => '이 Python은 이미 목록에 있습니다';

  @override
  String importPythonSuccess(String version) {
    return 'Python $version 추가됨';
  }

  @override
  String get installVscode => 'VSCode 설치';

  @override
  String get installVscodeSubtitle =>
      'Visual Studio Code가 설치되지 않았습니다. 앱에서 프로젝트를 직접 열려면 설치하세요.';

  @override
  String get envSetupTitle => '환경';

  @override
  String get envSetupSubtitle => 'Odoo 개발을 위한 필수 사항을 확인하고 설치합니다.';

  @override
  String get envGit => 'Git';

  @override
  String get envGitDesc => '버전 관리 — Odoo 소스 코드 클론에 필요합니다.';

  @override
  String get envDocker => 'Docker';

  @override
  String get envDockerDesc => 'nginx 리버스 프록시 및 PostgreSQL용 컨테이너 런타임.';

  @override
  String get envPython => 'Python';

  @override
  String get envPythonDesc => 'Odoo에 필요한 런타임. Python 3.10+ 권장.';

  @override
  String envPythonVersions(int count) {
    return '$count개 버전 발견';
  }

  @override
  String get envNginx => 'Nginx';

  @override
  String get envNginxDesc => '로컬 개발 HTTPS 도메인용 리버스 프록시.';

  @override
  String get envNginxConfigured => '구성됨';

  @override
  String get envNginxNotConfigured => '구성되지 않음';

  @override
  String get envVscode => 'VSCode';

  @override
  String get envVscodeDesc => 'Odoo 디버그를 지원하는 권장 편집기.';

  @override
  String get envCheckAll => '모두 확인';

  @override
  String get envAllGood => '모든 필수 사항이 준비되었습니다!';

  @override
  String envSomeIssues(int count) {
    return '$count개 항목에 주의가 필요합니다';
  }

  @override
  String get installed => '설치됨';

  @override
  String get notInstalled => '설치되지 않음';

  @override
  String get gitInstallTitle => 'Git 설치';

  @override
  String get gitInstallSubtitle => 'Odoo 소스 코드를 클론하려면 Git이 필요합니다.';

  @override
  String get gitInstallMacNote =>
      'macOS에서는 Xcode Command Line Tools 설치 프로그램이 열립니다.';

  @override
  String get envAutoSetup => '자동 설정';

  @override
  String get envRestartRequired => '재시작 필요';

  @override
  String get envRestartMessage =>
      'WSL이 설치되었습니다. 컴퓨터를 재시작한 후 자동 설정을 다시 실행하여 Docker 설치를 계속하세요.';

  @override
  String get envRestartNow => '지금 재시작';

  @override
  String get projectInfo => '프로젝트 정보';

  @override
  String get projectInfoDomain => '도메인';

  @override
  String get projectInfoNginxNotSetup => '구성되지 않음';

  @override
  String get projectInfoDbName => '데이터베이스 이름';

  @override
  String get projectInfoDbNameHint => '예: mydb';

  @override
  String get createDatabase => '데이터베이스 생성';

  @override
  String get creatingDatabase => '생성 중...';

  @override
  String dbCreated(String name) {
    return '데이터베이스 \"$name\" 생성 완료!';
  }

  @override
  String dbFailed(String error) {
    return '데이터베이스 생성 실패: $error';
  }

  @override
  String get noPostgresContainer => '실행 중인 PostgreSQL Docker 컨테이너 없음';

  @override
  String get dbHostNotSet =>
      'odoo.conf에 db_host가 없어 Odoo는 Docker 컨테이너가 아니라 이 컴퓨터에 설치된 PostgreSQL에 연결합니다. 컨테이너를 사용하려면 db_host = localhost로 설정하세요.';

  @override
  String dbOnOtherServer(String name, int port) {
    return '$port 포트는 Docker 컨테이너가 아닌 다른 PostgreSQL 서버로 연결되며, 그 서버에는 데이터가 있는 데이터베이스 \"$name\"이(가) 이미 있습니다. 해당 데이터베이스는 변경되지 않았고 컨테이너의 데이터베이스는 비어 있습니다. 다른 서버(또는 SSH 터널)를 중지하거나 컨테이너의 포트를 변경하세요.';
  }

  @override
  String dbOdooCannotOpen(String error) {
    return 'Odoo의 Python이 odoo.conf 설정으로 데이터베이스를 열 수 없어 초기화하지 않았습니다: $error. 사용자와 비밀번호를 확인하고, 다른 PostgreSQL이 같은 포트를 사용하는지 확인하세요.';
  }

  @override
  String get dbNameInvalid =>
      '데이터베이스 이름에는 영문자, 숫자, \"_\", \"-\", \".\"만 사용할 수 있습니다(최대 63자, \"-\" 또는 \".\"로 시작할 수 없음).';

  @override
  String get odooConfDbFixedByLaunchJson =>
      'odoo.conf를 업데이트했지만 .vscode/launch.json에 데이터베이스(-d 또는 --db-filter)가 지정되어 있어 그 값이 우선합니다';

  @override
  String get noDatabases => '이 PostgreSQL 서버에는 아직 데이터베이스가 없습니다';

  @override
  String noPostgresContainerOnPort(int port) {
    return '이 프로젝트의 db_port인 $port 포트에서 실행 중인 PostgreSQL Docker 컨테이너가 없습니다';
  }

  @override
  String dbHostRemote(String host) {
    return '이 프로젝트의 데이터베이스 서버는 $host에 있습니다. 앱은 이 컴퓨터의 Docker 컨테이너에 있는 데이터베이스만 관리할 수 있습니다.';
  }

  @override
  String dbExistsNotEmpty(String name) {
    return '데이터베이스 \"$name\"에 이미 데이터가 있습니다. 변경된 것은 없습니다. 다시 초기화하면 설정과 admin 비밀번호를 덮어쓰게 됩니다. \"데이터베이스 선택\"에서 선택하거나 다른 이름을 입력하세요.';
  }

  @override
  String get odooConfDbLineMissing =>
      'odoo.conf가 변경되지 않았습니다: db_name 또는 dbfilter 항목이 없습니다';

  @override
  String get odooConfDbOutsideProject =>
      'odoo.conf가 변경되지 않았습니다: 서버가 프로젝트 폴더 밖의 파일을 사용합니다. 해당 파일의 db_name을 직접 수정하세요.';

  @override
  String odooConfReadFailed(String error) {
    return 'odoo.conf에서 포트를 읽을 수 없음: $error';
  }

  @override
  String listDatabasesFailed(String error) {
    return '데이터베이스 목록을 가져올 수 없음: $error';
  }

  @override
  String get saved => '저장됨';

  @override
  String get gitSettingsTitle => 'GitHub 설정';

  @override
  String get gitSettingsDescription =>
      'git-repositories 스크립트용 토큰 및 조직 (Odoo 프로젝트에서 사용)';

  @override
  String get gitToken => 'GitHub 토큰';

  @override
  String get gitOrg => '조직';

  @override
  String get gitOrgHint => '예: my-org';

  @override
  String workspaceViewTitle(String name) {
    return '워크스페이스 — $name';
  }

  @override
  String get workspaceView => '워크스페이스 뷰';

  @override
  String get workspaceViewScanning => '저장소 스캔 중...';

  @override
  String get workspaceViewNoRepos => 'addons/에서 git 저장소를 찾을 수 없습니다';

  @override
  String workspaceViewRepoCount(int count) {
    return '$count개 저장소';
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
    return '$count개 변경';
  }

  @override
  String workspaceViewBehind(int count) {
    return '$count개 뒤처짐';
  }

  @override
  String workspaceViewAhead(int count) {
    return '$count개 앞섬';
  }

  @override
  String get workspaceViewNewBranch => '새 브랜치 이름';

  @override
  String get workspaceViewCreateBranch => '브랜치 생성';

  @override
  String get workspaceViewFetching => '가져오는 중...';

  @override
  String get workspaceViewPulling => 'Pull 중...';

  @override
  String get workspaceViewPushing => 'Push 중...';

  @override
  String get workspaceViewSwitching => '전환 중...';

  @override
  String get closeBehavior => '닫기 동작';

  @override
  String get closeBehaviorExit => '앱 종료';

  @override
  String get closeBehaviorTray => '시스템 트레이로 최소화';

  @override
  String get newWindow => 'New Window';

  @override
  String get quitAll => 'Quit All';

  @override
  String get trayShow => '표시';

  @override
  String get trayQuit => '종료';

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
    return '아직 publish되지 않은 브랜치의 커밋 $count개';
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
    return '커밋 $count개가 어떤 원격에도 없습니다. 다른 브랜치에 없으면 삭제 시 사라집니다';
  }

  @override
  String get gitBranchStaleUnknown => '이 브랜치의 커밋이 원격에 있는지 확인하지 못했습니다';

  @override
  String get gitBranchNoneStale =>
      '오래된 브랜치가 없습니다. 현재 체크아웃된 브랜치를 제외하고, 원격 브랜치를 따르는 모든 브랜치의 원격 브랜치가 그대로 있습니다.';

  @override
  String gitBranchOnlyCopy(int count, String branch) {
    return '커밋 $count개가 \"$branch\"에만 있습니다. 여기와 원격에서 모두 삭제하면 사라집니다.';
  }

  @override
  String gitBranchPRUnknown(String branch) {
    return '\"$branch\"에 열린 Pull Request가 있는지 확인하지 못했습니다.';
  }

  @override
  String gitBranchCopiesUnknown(String branch, String reason) {
    return '다른 브랜치에 \"$branch\"의 커밋이 있는지 확인하지 못했습니다. 사라질 수 있습니다: $reason';
  }

  @override
  String gitBranchFetchFailed(String reason) {
    return '원격에서 업데이트하지 못해 표시된 원격 정보가 오래되었을 수 있습니다: $reason';
  }

  @override
  String get gitBranchShallow => 'Shallow clone: 원격의 다른 브랜치는 표시되지 않습니다.';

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
  String get prGhNoToken => 'GitHub Token이 설정되지 않았습니다';

  @override
  String get prGhNoTokenDesc =>
      'Pull request를 생성하려면 Settings > Git에서\nPersonal Access Token이 포함된 GitHub 계정을 추가해야 합니다.\n\nToken에 \'repo\' 권한이 필요합니다.';

  @override
  String get prGhGoToGitSettings => 'Git Settings로 이동';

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
  String get publishModulesDesc => 'git이 없는 로컬 모듈에 대해 GitHub 저장소 생성';

  @override
  String get publishModulesNoModules => 'addons/의 모든 모듈에 이미 git이 초기화되어 있습니다';

  @override
  String get publishModulesNoOrg =>
      'Git organization이 설정되지 않았습니다. 프로젝트를 편집하여 organization을 먼저 설정해 주세요.';

  @override
  String get publishModulesNoToken =>
      'Git 토큰을 찾을 수 없습니다. Settings > Git에서 git 계정을 설정해 주세요.';

  @override
  String get publishModulesScanning => '로컬 모듈 스캔 중...';

  @override
  String get publishModulesCreating => '저장소 생성 중...';

  @override
  String publishModulesSuccess(String name) {
    return '$name publish 성공';
  }

  @override
  String publishModulesFailed(String name, String error) {
    return '$name publish 실패: $error';
  }

  @override
  String get publishModulesSelect => 'Publish할 모듈 선택';

  @override
  String get publishModulesUnfinished => '완료되지 않음: 다시 게시하세요';

  @override
  String get publishModulesOtherRepo => '이 폴더는 이미 별도의 git 저장소입니다';

  @override
  String get publishModulesPublish => 'Publish';

  @override
  String publishModulesCreatingRepo(String name) {
    return '저장소 생성 중: $name';
  }

  @override
  String get shortcutsTitle => '단축키';

  @override
  String get shortcutsSubtitle => '앱 내 동작에 대한 키보드 단축키를 사용자 지정합니다.';

  @override
  String get shortcutsChange => '변경';

  @override
  String get shortcutsReset => '기본값으로 재설정';

  @override
  String get shortcutsResetAll => '모두 재설정';

  @override
  String get shortcutsCaptureTitle => '단축키 설정';

  @override
  String shortcutsCaptureFor(String action) {
    return '\"$action\"에 대한 키 조합을 누르세요:';
  }

  @override
  String get shortcutsCaptureHint => '키 조합을 누르세요...';

  @override
  String get shortcutsInvalidHint =>
      '보조 키(Ctrl, Cmd, Shift, Alt) 중 하나 이상을 포함해야 합니다.';

  @override
  String get discardSelected => 'Discard Selected';

  @override
  String get discardTitle => 'Discard Changes';

  @override
  String get discardAction => 'Discard';

  @override
  String discardConfirmMessage(int count) {
    return '다음 $count개 파일의 변경 사항이 폐기됩니다:';
  }

  @override
  String get discardWarning => '이 작업은 취소할 수 없습니다.';

  @override
  String discardUntrackedWarning(int count) {
    return '새 파일 $count개가 디스크에서 영구적으로 삭제됩니다.';
  }

  @override
  String discardFolderWarning(int count) {
    return '새 폴더 $count개가 무시된(ignored) 파일을 제외한 모든 내용과 함께 영구적으로 삭제됩니다.';
  }

  @override
  String errorPrefix(String error) {
    return '오류: $error';
  }

  @override
  String updateUpToDate(String version) {
    return 'v$version — 최신 버전입니다';
  }

  @override
  String get selectDatabase => '데이터베이스 선택';

  @override
  String get databaseSection => '데이터베이스';

  @override
  String get importDatabase => '데이터베이스 가져오기';

  @override
  String get gitRepositoriesSection => 'Git 리포지토리';

  @override
  String get noGitAccountsConfigured => '구성된 Git 계정이 없습니다. 설정 > Git에서 추가하세요.';

  @override
  String get entryMissing =>
      '이 항목이 목록에 더 이상 없어 변경 사항이 저장되지 않았습니다. 다른 창에서 제거했을 수 있습니다.';

  @override
  String get entryConfigUnreadable => '앱이 설정 파일을 읽을 수 없어 변경 사항이 저장되지 않았습니다.';

  @override
  String nginxAlreadyLinked(String subdomain) {
    return '다른 창에서 이미 이 항목을 서브도메인 \"$subdomain\"에 연결하여 아무것도 변경되지 않았습니다.';
  }

  @override
  String folderTaken(String path) {
    return '$path이(가) 이미 존재하고 비어 있지 않아 아무것도 변경되지 않았습니다.';
  }

  @override
  String folderTakenUse(String action) {
    return '해당 폴더를 사용하려면 이 대화 상자를 닫고 \"$action\"을(를) 선택하세요.';
  }

  @override
  String get folderTakenOtherName => '다른 이름을 입력하거나 다른 폴더를 선택하세요.';

  @override
  String get folderTakenPostgres =>
      'PostgreSQL 프로젝트라면 해당 폴더에서 \"docker compose up -d\"로 시작하세요. 아니라면 다른 기본 디렉토리를 선택하세요.';

  @override
  String postgresStartFailed(String path, String error) {
    return '$path에 파일을 만들었지만 컨테이너가 시작되지 않았습니다: $error';
  }

  @override
  String get postgresStartRetry => '원인을 해결하고 필요하면 포트를 변경한 다음 다시 생성하세요.';

  @override
  String postgresActionFailed(String error) {
    return 'PostgreSQL 명령 실패: $error';
  }

  @override
  String get folderNameInvalid => '/ 또는 \\ 없이 폴더 이름을 입력하세요.';

  @override
  String folderKept(String path) {
    return '프로젝트가 저장되었는지 확인할 수 없어 $path을(를) 그대로 두었습니다.';
  }

  @override
  String postgresDockerUnreachable(String error) {
    return 'Docker가 응답하지 않아 아무것도 만들지 않았습니다: $error';
  }

  @override
  String postgresContainerExists(String name, String folder) {
    return '기존 컨테이너 \"$name\"(폴더: $folder)을(를) 대체하게 되므로 아무것도 만들지 않았습니다. 해당 컨테이너를 시작하거나, 더 이상 필요 없으면 먼저 삭제하세요.';
  }

  @override
  String venvNotDeletedNoVenv(String path) {
    return '삭제하지 않음: $path은(는) 가상 환경이 아닙니다(pyvenv.cfg 없음).';
  }

  @override
  String venvNotDeleted(String path, String entries) {
    return '삭제하지 않음: $path에 가상 환경에 속하지 않는 파일이 있습니다: $entries';
  }

  @override
  String venvScanFailed(String error) {
    return '스캔 실패: $error';
  }

  @override
  String nginxFolderNotDeleted(String path) {
    return '아무것도 삭제하지 않았고 설정도 유지했습니다: $path에 nginx.conf와 conf.d가 모두 있지 않습니다.';
  }

  @override
  String nginxLeftBehind(String domain) {
    return '$domain에 대한 Nginx 설정은 이미 완료되어 그대로 남아 있습니다.';
  }

  @override
  String get entryPathTaken => '이 폴더는 이미 목록에 있어 아무것도 변경되지 않았습니다.';

  @override
  String get gitAccountNameTaken => '이미 이 이름을 사용하는 계정이 있습니다.';

  @override
  String get gitAccountMissing =>
      '이 계정이 설정 파일에 더 이상 없어 아무것도 변경되지 않았습니다. 다른 창에서 삭제했거나 이름을 바꿨을 수 있습니다.';

  @override
  String get gitAccountsUnreadable =>
      '앱이 설정 파일 odoo_auto_config.json의 \"gitAccounts\" 항목을 읽을 수 없습니다. 계정은 그 파일에 그대로 있습니다. 파일에서 이 항목을 수정하세요. 수정하기 전에는 여기에서 계정을 변경할 수 없습니다.';

  @override
  String get demoData => '데모 데이터';

  @override
  String clonedAndAdded(String name) {
    return '\"$name\" 복제 후 추가됨';
  }

  @override
  String clonedIntoWorkspace(String repo, String key) {
    return '\"$repo\"을(를) \"$key\"에 복제함';
  }

  @override
  String get runOdooServer => 'Odoo 서버 실행 및 브라우저 열기';

  @override
  String odooServerTitle(String name) {
    return 'Odoo 서버 — $name';
  }

  @override
  String get odooLaunchConfigMissing =>
      'Python 인터프리터 또는 odoo-bin을 찾을 수 없습니다. .vscode/launch.json을 확인하세요.';

  @override
  String get serverStatusStarting => '시작 중…';

  @override
  String get serverStatusRunning => '실행 중';

  @override
  String get serverStatusStopped => '중지됨';

  @override
  String get serverStatusError => '오류';

  @override
  String get serverStatusIdle => '대기';

  @override
  String get stopServer => '중지';

  @override
  String get restartServer => '재시작';

  @override
  String get clearLogs => '지우기';
}
