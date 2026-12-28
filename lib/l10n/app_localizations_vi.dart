// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class AppLocalizationsVi extends AppLocalizations {
  AppLocalizationsVi([String locale = 'vi']) : super(locale);

  @override
  String get appTitle => 'Workspace Configuration';

  @override
  String get navOdooProjects => 'Dự án Odoo';

  @override
  String get navProfiles => 'Hồ sơ';

  @override
  String get navPythonCheck => 'Kiểm tra Python';

  @override
  String get navVenvManager => 'Quản lý Venv';

  @override
  String get navVscodeConfig => 'Cấu hình VSCode';

  @override
  String get navSettings => 'Cài đặt';

  @override
  String get cancel => 'Hủy';

  @override
  String get general => 'Chung';

  @override
  String get cloneOdooSource => 'Clone Odoo';

  @override
  String get cloneOdooTitle => 'Clone mã nguồn Odoo';

  @override
  String get cloneOdooSubtitle =>
      'Clone mã nguồn Odoo từ GitHub để phát triển.';

  @override
  String get cloneOdooFolder => 'Tên thư mục';

  @override
  String get shallowClone => 'Shallow clone (--depth 1, tải nhanh hơn)';

  @override
  String get cloning => 'Đang clone...';

  @override
  String get delete => 'Xóa';

  @override
  String get save => 'Lưu';

  @override
  String get create => 'Tạo';

  @override
  String get edit => 'Sửa';

  @override
  String get import_ => 'Nhập';

  @override
  String get close => 'Đóng';

  @override
  String updateAvailable(String current, String latest) {
    return 'Có bản cập nhật: $current → $latest';
  }

  @override
  String get updateNow => 'Cập nhật ngay';

  @override
  String get dismiss => 'Bỏ qua';

  @override
  String configUnreadableInPlace(String path) {
    return 'App không đọc được file cấu hình nên chưa hiện dự án và cài đặt của bạn. Dữ liệu vẫn còn trong $path. Hãy sửa file đó (JSON hợp lệ, UTF-8, đúng cấu trúc gốc), app sẽ tự tải lại. Nếu bạn thay đổi gì trong app trước khi sửa, file sẽ được đổi tên thành bản .corrupt.';
  }

  @override
  String configUnreadableMovedAside(String path, String name) {
    return 'App không đọc được file cấu hình nên đã tạo file mới. Dữ liệu cũ nằm trong $path. Để khôi phục: mở thư mục, sửa file đó (JSON hợp lệ, UTF-8, đúng cấu trúc gốc), đóng hết cửa sổ app, xóa file $name mới, rồi đổi tên file đã sửa thành $name. Những thay đổi từ lúc đó sẽ mất. File cũ chứa token và mật khẩu, hãy xóa nếu không cần nữa.';
  }

  @override
  String configSaveFailed(String error) {
    return 'Thay đổi vừa rồi chưa được lưu vào file cấu hình, dù app có thể vẫn đang hiện nó. Hãy xử lý nguyên nhân rồi thực hiện lại thay đổi. $error';
  }

  @override
  String get userManual => 'Hướng dẫn sử dụng';

  @override
  String get updateDownloadFailed =>
      'Tải bản cập nhật thất bại. Vui lòng thử lại.';

  @override
  String get updateInstallFailed =>
      'Cài đặt bản cập nhật thất bại. Vui lòng thử lại.';

  @override
  String get updateCheckFailed =>
      'Không kiểm tra được bản cập nhật. Hãy kiểm tra mạng rồi thử lại.';

  @override
  String updateConfirm(String version) {
    return 'App sẽ tải bản $version. Sau đó mọi cửa sổ của app sẽ đóng, các server Odoo chạy từ app sẽ dừng, rồi app tự mở lại. Hãy chờ xong hoặc hủy việc đang chạy (cài đặt, restore database) ở mọi cửa sổ trước.';
  }

  @override
  String updateConfirmPortable(String version) {
    return 'App sẽ tải bản $version. Sau đó mọi cửa sổ của app sẽ đóng và các server Odoo chạy từ app sẽ dừng. Hãy đợi vài giây rồi tự mở lại app. Hãy chờ xong hoặc hủy việc đang chạy (cài đặt, restore database) ở mọi cửa sổ trước.';
  }

  @override
  String get updateOpenReleasePage => 'Mở trang tải';

  @override
  String get install => 'Cài đặt';

  @override
  String get refresh => 'Làm mới';

  @override
  String get rescan => 'Quét lại';

  @override
  String get rename => 'Đổi tên';

  @override
  String get browse => 'Duyệt...';

  @override
  String get settingsTitle => 'Cài đặt';

  @override
  String get settingsSubtitle => 'Tùy chỉnh giao diện và hiển thị.';

  @override
  String get themeMode => 'Tùy chỉnh giao diện';

  @override
  String get themeSystem => 'Hệ thống';

  @override
  String get themeLight => 'Sáng';

  @override
  String get themeDark => 'Tối';

  @override
  String get accentColor => 'Màu chủ đạo';

  @override
  String get preview => 'Xem trước';

  @override
  String get filledButton => 'Nút đặc';

  @override
  String get tonalButton => 'Nút tonal';

  @override
  String get outlined => 'Viền';

  @override
  String get language => 'Ngôn ngữ';

  @override
  String get projectsTitle => 'Dự án Odoo';

  @override
  String get projectsSubtitle =>
      'Tất cả dự án Odoo với truy cập nhanh. Nhập dự án có sẵn hoặc tạo mới.';

  @override
  String get projectsSearchHint => 'Tìm theo tên, đường dẫn, nhãn, port...';

  @override
  String get projectsEmpty =>
      'Chưa có dự án. Dùng Tạo nhanh hoặc Nhập để thêm.';

  @override
  String get projectsNoMatch => 'Không có dự án phù hợp.';

  @override
  String projectHttpPort(int port) {
    return 'HTTP: $port';
  }

  @override
  String projectLpPort(int port) {
    return 'LP: $port';
  }

  @override
  String get openInVscode => 'Mở trong VSCode';

  @override
  String get openInVisualStudio => 'Mở trong Visual Studio';

  @override
  String get noSlnFileFound => 'Không tìm thấy file .sln trong thư mục dự án';

  @override
  String get selectSlnFile => 'Chọn solution file';

  @override
  String get couldNotOpenVisualStudio => 'Không thể mở Visual Studio';

  @override
  String get gitPull => 'Git Pull';

  @override
  String get gitFetchFailed =>
      'Fetch lỗi — trạng thái remote có thể chưa cập nhật. Kiểm tra mạng/credential rồi thử lại.';

  @override
  String gitPullTitle(String name) {
    return 'Git Pull — $name';
  }

  @override
  String get gitPullNoScript =>
      'Không tìm thấy script git-repositories trong thư mục dự án (.sh hoặc .ps1)';

  @override
  String get gitPullRunning => 'Đang chạy...';

  @override
  String get gitPullDone => 'Hoàn tất!';

  @override
  String gitPullFailed(int code) {
    return 'Script thất bại với mã thoát $code';
  }

  @override
  String get gitPullNotARepo => 'Dự án này không phải là git repository';

  @override
  String get gitPullRebase => 'Pull (rebase)';

  @override
  String get gitPullRebaseAndPush => 'Pull (rebase) rồi push';

  @override
  String get gitDivergedHint =>
      'Local và remote đã tách nhánh. Pull (rebase) sẽ đặt các commit local lên trên các commit của remote.';

  @override
  String get gitPushBehindHint =>
      'Remote có commit mà máy này chưa có. Pull (rebase) rồi push sẽ lấy về trước rồi push lại.';

  @override
  String get gitPullRebaseAborted =>
      'Rebase gặp conflict nên đã huỷ — repo đã trở lại như trước. Hãy xử lý thủ công trong terminal.';

  @override
  String get gitPullRebaseStashConflict =>
      'Đã rebase, nhưng thay đổi chưa commit bị conflict với các commit mới. Thay đổi vẫn được giữ trong `git stash list` (autostash). Hãy xử lý các file conflict trước khi commit.';

  @override
  String get gitPullRebaseStuck =>
      'Rebase bị dừng và không huỷ được — repo vẫn đang rebase dở. Hãy chạy `git rebase --abort` trong terminal.';

  @override
  String get gitPullRebaseRefused =>
      'Repo này đang có rebase, merge, cherry-pick hoặc revert dở. Hãy hoàn tất hoặc huỷ nó trong terminal trước.';

  @override
  String gitHeadOtherBranch(String actual, String expected) {
    return 'Chưa làm gì cả: repo này đang ở nhánh \"$actual\", không phải \"$expected\". Có thể nhánh đã được chuyển ở ngoài app. Hãy kiểm tra lại nhánh rồi thử lại.';
  }

  @override
  String get gitHeadDetached =>
      'Chưa làm gì cả: repo này không ở nhánh nào (detached HEAD). Hãy chuyển sang một nhánh trước.';

  @override
  String get gitSelectivePull => 'Pull chọn lọc';

  @override
  String gitSelectivePullTitle(String name) {
    return 'Pull chọn lọc — $name';
  }

  @override
  String get gitSearchRepo => 'Tìm repository...';

  @override
  String gitSelectedRepos(int count) {
    return 'Repositories đã chọn ($count)';
  }

  @override
  String get gitNoReposFound => 'Không tìm thấy git repository trong addons/';

  @override
  String get gitClearList => 'Xóa danh sách';

  @override
  String get gitPullSelected => 'Pull đã chọn';

  @override
  String get gitCommit => 'Git Commit';

  @override
  String gitCommitTitle(String name) {
    return 'Git Commit — $name';
  }

  @override
  String get gitCommitMessage => 'Nội dung commit';

  @override
  String get gitCommitMessageHint => 'Mô tả thay đổi...';

  @override
  String get gitCommitNoChanges => 'Không có thay đổi để commit';

  @override
  String get gitCommitDone => 'Commit thành công!';

  @override
  String gitCommitAlreadyDone(String name) {
    return '$name: đã xong trong cửa sổ này. Muốn commit thay đổi mới hơn, hãy mở lại hộp thoại này.';
  }

  @override
  String gitCommitFailed(int code) {
    return 'Commit thất bại với mã thoát $code';
  }

  @override
  String gitCommitConflicts(String files) {
    return 'Chưa commit gì, các file này còn xung đột: $files. Hãy xử lý xung đột rồi tick chọn, hoặc chạy git add cho chúng trong terminal.';
  }

  @override
  String gitCommitPartialMerge(String files) {
    return 'Chưa commit gì: đang merge dở, chỉ commit được toàn bộ. File đã stage nhưng chưa tick: $files. Hãy tick cả chúng, hoặc bỏ stage.';
  }

  @override
  String gitCommitBlocked(String files) {
    return 'Chưa commit gì: phải commit cả phần xóa này vì đã có thứ mới chiếm chỗ: $files. Hãy tick thêm chúng.';
  }

  @override
  String gitCommitLeftOut(String files) {
    return 'Không nằm trong commit này: $files';
  }

  @override
  String gitCommitOutdated(String files) {
    return 'Chưa commit gì, các file này đã thay đổi từ lúc đọc danh sách: $files. Hãy tải lại danh sách.';
  }

  @override
  String gitCommitNestedRepo(String path) {
    return 'Bỏ qua $path vì bên trong có một git repo khác.';
  }

  @override
  String get gitCommitAndPush => 'Commit & Push';

  @override
  String get gitCommitOnly => 'Commit';

  @override
  String get gitPushAfterCommit => 'Push sau khi commit';

  @override
  String gitPushTitle(String name) {
    return 'Git Push — $name';
  }

  @override
  String get gitPushDone => 'Đã push!';

  @override
  String gitPushFailed(int code) {
    return 'Push thất bại với exit code $code';
  }

  @override
  String get gitSelectAll => 'Chọn tất cả';

  @override
  String get gitDeselectAll => 'Bỏ chọn tất cả';

  @override
  String gitStagedFiles(int count) {
    return '$count file được chọn';
  }

  @override
  String get gitNoReposWithChanges => 'Không có repository nào có thay đổi';

  @override
  String get openFolder => 'Mở thư mục';

  @override
  String get openInTerminal => 'Mở trong Terminal';

  @override
  String get openInBrowser => 'Mở trên trình duyệt';

  @override
  String get back => 'Quay lại';

  @override
  String get forward => 'Tiếp theo';

  @override
  String get removeFromList => 'Xóa khỏi danh sách';

  @override
  String get deleteProjectTitle => 'Xóa dự án?';

  @override
  String deleteProjectConfirm(String name) {
    return 'Xóa \"$name\" khỏi danh sách?';
  }

  @override
  String get alsoDeleteFromDisk => 'Đồng thời xóa thư mục dự án trên ổ đĩa';

  @override
  String deletedPath(String path) {
    return 'Đã xóa: $path';
  }

  @override
  String failedToDelete(String error) {
    return 'Xóa thất bại: $error';
  }

  @override
  String couldNotOpen(String path) {
    return 'Không thể mở: $path';
  }

  @override
  String get couldNotOpenVscode => 'Không thể mở VSCode';

  @override
  String get couldNotOpenTerminal => 'Không thể mở Terminal';

  @override
  String get editProject => 'Sửa dự án';

  @override
  String get importExistingProject => 'Nhập dự án có sẵn';

  @override
  String get projectDirectory => 'Thư mục dự án';

  @override
  String get browseToSelect => 'Duyệt để chọn...';

  @override
  String get portsAutoDetected => 'Ports được tự động phát hiện từ odoo.conf';

  @override
  String get projectName => 'Tên dự án';

  @override
  String get descriptionOptional => 'Mô tả (tùy chọn)';

  @override
  String get descriptionHint => 'VD: Dự án thuế Ba Lan cho khách hàng X';

  @override
  String get httpPort => 'Cổng HTTP';

  @override
  String get longpollingPort => 'Cổng Longpolling';

  @override
  String get selectProjectDirectory => 'Chọn thư mục dự án Odoo có sẵn';

  @override
  String get quickCreateTitle => 'Tạo nhanh';

  @override
  String get noProfilesFound => 'Chưa có hồ sơ. Vui lòng tạo hồ sơ trước.';

  @override
  String get profile => 'Hồ sơ';

  @override
  String get baseDirectory => 'Thư mục gốc';

  @override
  String get projectNameHint => 'VD: my_odoo_project';

  @override
  String get portsMustBeDifferent => 'Cổng HTTP và longpolling phải khác nhau';

  @override
  String get creating => 'Đang tạo...';

  @override
  String get createProject => 'Tạo dự án';

  @override
  String get done => 'Hoàn tất!';

  @override
  String get profilesTitle => 'Hồ sơ';

  @override
  String get newProfile => 'Hồ sơ mới';

  @override
  String get profilesSubtitle =>
      'Lưu cấu hình venv + odoo-bin để tạo dự án nhanh.';

  @override
  String get profilesEmpty => 'Chưa có hồ sơ. Tạo một hồ sơ để bắt đầu.';

  @override
  String get deleteProfileTitle => 'Xóa hồ sơ?';

  @override
  String deleteProfileConfirm(String name) {
    return 'Xóa \"$name\"?';
  }

  @override
  String get editProfile => 'Sửa hồ sơ';

  @override
  String get profileName => 'Tên hồ sơ';

  @override
  String get profileNameHint => 'VD: Odoo 17';

  @override
  String get virtualEnvironment => 'Môi trường ảo';

  @override
  String get selectVenv => 'Chọn venv';

  @override
  String get odooBinPath => 'Đường dẫn odoo-bin';

  @override
  String get odooBinPathHint => '/đường/dẫn/tới/odoo/odoo-bin';

  @override
  String get selectOdooBin => 'Chọn odoo-bin';

  @override
  String get odooSourceDirectory => 'Thư mục mã nguồn Odoo';

  @override
  String get odooSourceHint => '/đường/dẫn/tới/odoo (sẽ tạo symlink)';

  @override
  String get selectOdooSourceDirectory => 'Chọn thư mục mã nguồn Odoo';

  @override
  String get odooVersion => 'Phiên bản Odoo';

  @override
  String odooVersionLabel(String version) {
    return 'Odoo $version';
  }

  @override
  String get databaseConnection => 'Kết nối cơ sở dữ liệu';

  @override
  String get host => 'Host';

  @override
  String get port => 'Port';

  @override
  String get user => 'Tên đăng nhập';

  @override
  String get password => 'Mật khẩu';

  @override
  String get passwordHint => 'Để trống sẽ tự động tạo';

  @override
  String get sslMode => 'Chế độ SSL';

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
  String get pythonCheckTitle => 'Kiểm tra cấu hình Python';

  @override
  String get pythonCheckSubtitle =>
      'Phát hiện các phiên bản Python, pip và module venv đã cài đặt.';

  @override
  String get scanningPython => 'Đang quét các phiên bản Python...';

  @override
  String get error => 'Lỗi';

  @override
  String get noPythonFound => 'Không tìm thấy Python';

  @override
  String get noPythonFoundSubtitle =>
      'Không phát hiện Python nào. Vui lòng cài đặt Python 3.8+.';

  @override
  String pythonVersion(String version) {
    return 'Python $version';
  }

  @override
  String pathLabel(String path) {
    return 'Đường dẫn: $path';
  }

  @override
  String pipVersion(String version) {
    return 'pip $version';
  }

  @override
  String get venvModule => 'module venv';

  @override
  String get venvTitle => 'Môi trường ảo';

  @override
  String get registered => 'Đã đăng ký';

  @override
  String get scan => 'Quét';

  @override
  String get createNew => 'Tạo mới';

  @override
  String get venvRegisteredSubtitle =>
      'Các môi trường ảo đã lưu để truy cập nhanh.';

  @override
  String get noRegisteredVenvs => 'Chưa có venv nào';

  @override
  String get noRegisteredVenvsSubtitle =>
      'Tạo venv mới hoặc quét và đăng ký venv có sẵn.';

  @override
  String get scanSubtitle => 'Quét thư mục để tìm các môi trường ảo có sẵn.';

  @override
  String get scanDirectory => 'Thư mục quét';

  @override
  String get scanning => 'Đang quét...';

  @override
  String get scanningVenvs => 'Đang quét tìm môi trường ảo...';

  @override
  String get noVenvsFound => 'Không tìm thấy môi trường ảo';

  @override
  String get noVenvsFoundSubtitle => 'Thử quét thư mục khác hoặc tăng độ sâu.';

  @override
  String get registerThisVenv => 'Đăng ký venv này';

  @override
  String get registeredChip => 'Đã đăng ký';

  @override
  String get listInstalledPackages => 'Xem danh sách package';

  @override
  String get pipInstallPackage => 'pip install package';

  @override
  String get installRequirements => 'Cài đặt requirements.txt';

  @override
  String get valid => 'Hợp lệ';

  @override
  String get broken => 'Hỏng';

  @override
  String get deleteVenvTitle => 'Xóa môi trường ảo?';

  @override
  String deleteVenvConfirm(String name) {
    return 'Xóa \"$name\" khỏi danh sách?';
  }

  @override
  String get alsoDeleteVenvFromDisk => 'Đồng thời xóa thư mục venv trên ổ đĩa';

  @override
  String registeredVenv(String name) {
    return 'Đã đăng ký: $name';
  }

  @override
  String get filePNotFound => 'Không tìm thấy file';

  @override
  String get renameVenv => 'Đổi tên venv';

  @override
  String get labelField => 'Nhãn';

  @override
  String get labelHint => 'VD: Odoo 17 Production';

  @override
  String get createVenvSubtitle => 'Tạo môi trường ảo Python cho dự án Odoo.';

  @override
  String get pythonVersionLabel => 'Phiên bản Python';

  @override
  String pythonVersionDetail(String version, String path) {
    return 'Python $version ($path)';
  }

  @override
  String get noPythonWithVenv => 'Không tìm thấy Python hỗ trợ venv';

  @override
  String get targetDirectory => 'Thư mục đích';

  @override
  String get venvName => 'Tên môi trường ảo';

  @override
  String get venvNameHint => 'venv';

  @override
  String get createVenv => 'Tạo Venv';

  @override
  String get installedPackages => 'Packages đã cài';

  @override
  String packagesCount(int count) {
    return '$count packages';
  }

  @override
  String get searchPackages => 'Tìm packages...';

  @override
  String errorLabel(String error) {
    return 'Lỗi: $error';
  }

  @override
  String get packageHeader => 'Package';

  @override
  String get versionHeader => 'Phiên bản';

  @override
  String get noPackagesFound => 'Không tìm thấy package.';

  @override
  String installPackagesTitle(String name) {
    return 'Cài đặt Packages — $name';
  }

  @override
  String get packagesField => 'Package(s)';

  @override
  String get packagesFieldHint => 'VD: requests paramiko flask>=2.0';

  @override
  String get outputPlaceholder => 'Kết quả sẽ hiển thị ở đây...';

  @override
  String get vscodeConfigTitle => 'Cấu hình VSCode';

  @override
  String get vscodeConfigSubtitle =>
      'Sinh file .vscode/launch.json để debug Odoo.';

  @override
  String get configurationName => 'Tên cấu hình';

  @override
  String get configurationNameHint => 'VD: Debug Odoo Thuế Ba Lan';

  @override
  String get projectDirectoryVscode => 'Thư mục dự án (nơi tạo .vscode/)';

  @override
  String get noRegisteredVenvsHint => 'Chưa có venv đăng ký';

  @override
  String get generating => 'Đang tạo...';

  @override
  String get generateLaunchJson => 'Tạo launch.json';

  @override
  String get previewLabel => 'Xem trước:';

  @override
  String get folderStructureTitle => 'Tạo cấu trúc thư mục';

  @override
  String get folderStructureSubtitle =>
      'Tạo cấu trúc thư mục dự án Odoo tiêu chuẩn.';

  @override
  String get generateStructure => 'Tạo cấu trúc';

  @override
  String get addons => 'addons';

  @override
  String get thirdPartyAddons => 'third_party_addons';

  @override
  String get config => 'config';

  @override
  String get venv => 'venv';

  @override
  String get noOutputYet => 'Chưa có kết quả...';

  @override
  String get colorOdooPurple => 'Tím Odoo';

  @override
  String get colorBlue => 'Xanh dương';

  @override
  String get colorTeal => 'Xanh mòng két';

  @override
  String get colorGreen => 'Xanh lá';

  @override
  String get colorOrange => 'Cam';

  @override
  String get colorRed => 'Đỏ';

  @override
  String get colorPink => 'Hồng';

  @override
  String get colorIndigo => 'Chàm';

  @override
  String get colorCyan => 'Lam';

  @override
  String get colorDeepPurple => 'Tím đậm';

  @override
  String get colorAmber => 'Hổ phách';

  @override
  String get colorBrown => 'Nâu';

  @override
  String get installPython => 'Cài đặt Python';

  @override
  String get installPythonTitle => 'Cài đặt Python';

  @override
  String get installPythonSubtitle =>
      'Chọn phiên bản Python để cài đặt bằng trình quản lý gói hệ thống.';

  @override
  String get selectVersion => 'Chọn phiên bản';

  @override
  String get installing => 'Đang cài đặt...';

  @override
  String get installComplete => 'Cài đặt hoàn tất! Đang quét lại...';

  @override
  String get installFailed =>
      'Cài đặt thất bại. Kiểm tra log để biết chi tiết.';

  @override
  String get uninstallPython => 'Gỡ cài đặt Python';

  @override
  String uninstallPythonConfirm(String version) {
    return 'Bạn có chắc muốn gỡ cài đặt Python $version?';
  }

  @override
  String get uninstalling => 'Đang gỡ cài đặt...';

  @override
  String get symlinkErrorTitle => 'Không thể tạo symlink';

  @override
  String get symlinkErrorDesc =>
      'Windows yêu cầu bật Developer Mode để tạo symbolic link. Project chưa được tạo.';

  @override
  String get symlinkErrorSteps => 'Cách bật Developer Mode:';

  @override
  String get symlinkErrorStep1 => '1. Mở Windows Settings (Win + I)';

  @override
  String get symlinkErrorStep2 => '2. Vào System > For developers';

  @override
  String get symlinkErrorStep3 => '3. Bật Developer Mode';

  @override
  String get symlinkErrorStep4 => '4. Quay lại và thử tạo project';

  @override
  String get symlinkErrorRetry =>
      'Sau khi bật Developer Mode, hãy thử tạo lại project.';

  @override
  String get packageManagerNotFound => 'Không tìm thấy trình quản lý gói';

  @override
  String get packageManagerNotFoundWindows =>
      'Cần winget để cài Python. Vui lòng cài App Installer từ Microsoft Store.';

  @override
  String get packageManagerNotFoundMac =>
      'Cần Homebrew. Cài đặt tại https://brew.sh';

  @override
  String get packageManagerNotFoundLinux =>
      'Cần apt và pkexec (polkit) để cài đặt Python.';

  @override
  String get navOtherProjects => 'Dự án khác';

  @override
  String get wsTitle => 'Dự án khác';

  @override
  String get wsSubtitle =>
      'Quản lý tất cả dự án phát triển. Truy cập nhanh và mở trong VSCode.';

  @override
  String get wsSearchHint => 'Tìm theo tên, đường dẫn, loại...';

  @override
  String get wsEmpty => 'Chưa có workspace. Nhập thư mục để bắt đầu.';

  @override
  String get wsNoMatch => 'Không có workspace phù hợp.';

  @override
  String get wsFilterByType => 'Lọc theo loại';

  @override
  String get wsShowAll => 'Hiện tất cả';

  @override
  String get wsDeleteTitle => 'Xóa workspace?';

  @override
  String wsDeleteConfirm(String name) {
    return 'Xóa \"$name\" khỏi danh sách?';
  }

  @override
  String get wsImport => 'Nhập Workspace';

  @override
  String get wsEdit => 'Sửa Workspace';

  @override
  String get wsDirectory => 'Thư mục';

  @override
  String get wsSelectDirectory => 'Chọn thư mục workspace';

  @override
  String get wsName => 'Tên';

  @override
  String get wsType => 'Loại';

  @override
  String get wsTypeHint => 'VD: Flutter, React, .NET';

  @override
  String get wsSelectType => 'Chọn loại';

  @override
  String get wsDescriptionHint => 'VD: Dự án frontend cho khách hàng X';

  @override
  String get wsizeSmall => 'Nhỏ';

  @override
  String get wsizeMedium => 'Vừa';

  @override
  String get wsizeLarge => 'Lớn';

  @override
  String get wsViewList => 'Dạng danh sách';

  @override
  String get wsViewGrid => 'Dạng lưới';

  @override
  String get favourite => 'Thêm vào yêu thích';

  @override
  String get unfavourite => 'Bỏ yêu thích';

  @override
  String get showFavouritesOnly => 'Chỉ yêu thích';

  @override
  String get showGitPendingOnly => 'Project có thay đổi Git chưa push';

  @override
  String get showPullPendingOnly => 'Project cần pull';

  @override
  String pullAllProjects(int count) {
    return 'Pull tất cả ($count)';
  }

  @override
  String pullAllProjectsTitle(int count) {
    return 'Pull tất cả — $count project';
  }

  @override
  String get wsPort => 'Port (tùy chọn)';

  @override
  String get wsPortHint => 'VD: 3000, 8080';

  @override
  String get nginxSettings => 'Nginx Reverse Proxy';

  @override
  String get nginxConfDir => 'Thư mục conf.d';

  @override
  String get nginxConfDirHint => 'VD: /đường/dẫn/tới/conf.d';

  @override
  String get nginxDomainSuffix => 'Hậu tố domain';

  @override
  String get nginxDomainSuffixHint => 'VD: .namchamvinhcuu.test';

  @override
  String get nginxContainerName => 'Tên Docker Container';

  @override
  String get nginxContainerNameHint => 'VD: nginx';

  @override
  String get nginxSetup => 'Cấu hình Nginx';

  @override
  String get nginxRemove => 'Gỡ Nginx';

  @override
  String nginxDomain(String domain) {
    return '$domain';
  }

  @override
  String nginxSetupSuccess(String domain) {
    return 'Đã cấu hình Nginx: $domain';
  }

  @override
  String nginxRemoveSuccess(String domain) {
    return 'Đã gỡ Nginx: $domain';
  }

  @override
  String nginxFailed(String error) {
    return 'Lỗi Nginx: $error';
  }

  @override
  String odooConfUpdateFailed(String error) {
    return 'Không cập nhật được odoo.conf: $error';
  }

  @override
  String odooConfPortLineMissing(String keys) {
    return 'Chưa đổi được port: odoo.conf không có dòng $keys';
  }

  @override
  String odooConfOutsideProject(String path) {
    return 'Chưa đổi được port: server dùng file conf nằm ngoài thư mục project, hãy sửa tay: $path';
  }

  @override
  String odooPortFixedByLaunchJson(int port) {
    return 'Server vẫn sẽ dùng port $port: port này được đặt trong .vscode/launch.json';
  }

  @override
  String nginxNotFullyApplied(String error) {
    return 'Đã đổi cấu hình Nginx nhưng chưa áp dụng hết: $error';
  }

  @override
  String nginxStillUsed(String domain) {
    return 'Đã bỏ liên kết. $domain vẫn chạy vì project khác đang dùng chung cấu hình Nginx này.';
  }

  @override
  String nginxConfKept(String file) {
    return 'File cấu hình không giống hẳn bản app tạo ra, nên được giữ lại với tên $file trong cùng thư mục.';
  }

  @override
  String nginxPortsUnclear(String file, String ports) {
    return 'Project đã dùng port mới, nhưng không rõ phải thay port nào trong $file nên file này chưa được sửa. Hãy tự sửa file rồi reload Nginx. Port mới: $ports.';
  }

  @override
  String portMismatch(String place, String ports) {
    return '$place vẫn dùng $ports. Hãy sửa project rồi bấm Lưu để áp dụng port của project.';
  }

  @override
  String get nginxNotConfigured => 'Cấu hình Nginx trong Cài đặt trước';

  @override
  String nginxConfirmRemove(String name) {
    return 'Gỡ cấu hình nginx cho \"$name\"?';
  }

  @override
  String get nginxNoPort => 'Cần thiết lập port trước khi cấu hình Nginx';

  @override
  String get nginxSaved => 'Đã lưu cấu hình Nginx';

  @override
  String get nginxSubdomain => 'Subdomain';

  @override
  String nginxPreviewDomain(String domain) {
    return 'Domain: $domain';
  }

  @override
  String get dockerStatus => 'Docker';

  @override
  String get dockerInstalled => 'Đã cài đặt';

  @override
  String get dockerNotInstalled => 'Chưa cài đặt';

  @override
  String get dockerRunning => 'Đang chạy';

  @override
  String get dockerStopped => 'Đã dừng';

  @override
  String get startDockerDesktop => 'Khởi động Docker';

  @override
  String dockerStartDenied(String command) {
    return 'Docker đang chạy, nhưng tài khoản của bạn chưa được phép dùng. Chạy lệnh này trong terminal, rồi đăng xuất và đăng nhập lại: $command';
  }

  @override
  String dockerStartFailed(String error) {
    return 'Không khởi động được Docker: $error';
  }

  @override
  String get dockerStartNoAnswer =>
      'Đã khởi động Docker nhưng chưa thấy phản hồi. Hãy kiểm tra lại sau ít phút.';

  @override
  String get envCheckFailed =>
      'Kiểm tra bị lỗi nên chưa biết máy đã cài những gì';

  @override
  String get starting => 'Đang khởi động...';

  @override
  String get dockerInstall => 'Cài đặt Docker';

  @override
  String get dockerInstallTitle => 'Cài đặt Docker';

  @override
  String get dockerInstallSubtitle =>
      'Cài đặt Docker Desktop bằng trình quản lý gói hệ thống.';

  @override
  String dockerVersion(String version) {
    return '$version';
  }

  @override
  String get dockerOpenDesktop => 'Vui lòng mở Docker Desktop để khởi động.';

  @override
  String get nginxInitTitle => 'Khởi tạo Nginx Project';

  @override
  String get nginxInitSubtitle =>
      'Tạo cấu trúc thư mục nginx với docker-compose, SSL certs và config.';

  @override
  String get nginxInitBaseDir => 'Thư mục gốc';

  @override
  String get nginxInitFolderName => 'Tên thư mục';

  @override
  String get nginxInitDomain => 'Domain (cho SSL cert)';

  @override
  String get nginxInitDomainHint => 'VD: namchamvinhcuu.test';

  @override
  String get nginxImport => 'Nhập có sẵn';

  @override
  String get nginxPortCheck => 'Kiểm tra Port';

  @override
  String nginxPortFree(int port) {
    return 'Port $port sẵn sàng';
  }

  @override
  String nginxPortInUse(int port, String process, String pid) {
    return 'Port $port đang bị chiếm bởi $process (PID: $pid)';
  }

  @override
  String nginxPortDocker(int port, String name) {
    return 'Port $port — Docker container \"$name\"';
  }

  @override
  String get nginxDockerRunning => 'Docker nginx đang chạy';

  @override
  String get nginxDockerStopped => 'Docker nginx chưa chạy';

  @override
  String get dockerNotInstalledBanner =>
      'Docker chưa được cài đặt. Cài Docker để sử dụng đầy đủ chức năng.';

  @override
  String get dockerNotRunningBanner =>
      'Docker daemon chưa chạy. Khởi động Docker Desktop để sử dụng đầy đủ chức năng.';

  @override
  String get dockerGoToSettings => 'Đi tới Cài đặt';

  @override
  String get nginxKillProcess => 'Dừng tiến trình';

  @override
  String nginxKillConfirm(String process, String pid, int port) {
    return 'Dừng $process (PID: $pid) để giải phóng port $port?';
  }

  @override
  String nginxKillSuccess(int port) {
    return 'Đã dừng tiến trình. Port $port đã sẵn sàng.';
  }

  @override
  String nginxKillFailed(String error) {
    return 'Không thể dừng tiến trình: $error';
  }

  @override
  String get nginxLocalDetected => 'Phát hiện nginx cài trực tiếp';

  @override
  String get nginxLocalDisableHint =>
      'Để tắt nginx local không tự khởi động lại:';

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
  String get nginxInitCreate => 'Tạo cấu trúc';

  @override
  String get nginxDeleteTitle => 'Xóa cấu hình Nginx?';

  @override
  String get nginxDeleteConfirmText =>
      'Thao tác này sẽ xóa cấu hình nginx khỏi ứng dụng.';

  @override
  String get nginxDeleteAlsoFolder => 'Đồng thời xóa thư mục nginx trên ổ đĩa';

  @override
  String get nginxDeleted => 'Đã xóa cấu hình Nginx';

  @override
  String nginxInitSuccess(String path) {
    return 'Đã tạo nginx project tại $path';
  }

  @override
  String nginxInitFailed(String error) {
    return 'Thất bại: $error';
  }

  @override
  String get nginxInitMkcertRequired => 'Cần mkcert để tạo chứng chỉ SSL';

  @override
  String get nginxInitMkcertInstall =>
      'Bấm nút bên dưới để cài đặt mkcert tự động.';

  @override
  String get nginxInvalidSubdomain =>
      'Chỉ cho phép chữ thường, số và dấu gạch ngang';

  @override
  String get nginxDomainConflict => 'Subdomain này đã được sử dụng';

  @override
  String get nginxLink => 'Liên kết Nginx có sẵn';

  @override
  String get nginxLinkSubdomain => 'Subdomain có sẵn';

  @override
  String get nginxLinkHint => 'Chọn conf đã tạo trước đó';

  @override
  String nginxLinked(String domain) {
    return 'Đã liên kết: $domain';
  }

  @override
  String nginxPortConflict(int port, String name) {
    return 'Port $port đã được proxy bởi \"$name\"';
  }

  @override
  String get postgresStatus => 'PostgreSQL Client Tools';

  @override
  String get postgresInstalled => 'Đã cài đặt';

  @override
  String get postgresNotInstalled => 'Chưa cài đặt';

  @override
  String get postgresRunning => 'Server đang chạy';

  @override
  String get postgresStopped => 'Server không chạy';

  @override
  String get postgresInstall => 'Cài đặt';

  @override
  String get postgresInstallTitle => 'Cài đặt PostgreSQL Client Tools';

  @override
  String get postgresInstallSubtitle =>
      'Cài đặt công cụ client (psql, pg_dump, pg_restore, createdb, dropdb) để quản lý cơ sở dữ liệu PostgreSQL.';

  @override
  String get postgresClientTools => 'Công cụ Client';

  @override
  String get postgresClientNote =>
      'Tùy chọn — Công cụ client (psql, pg_dump...) dùng cho thao tác database thủ công. Không bắt buộc nếu dùng PostgreSQL Docker, vì Odoo kết nối trực tiếp và các công cụ đã có sẵn trong container.';

  @override
  String get postgresToolAvailable => 'Có sẵn';

  @override
  String get postgresToolMissing => 'Thiếu';

  @override
  String get postgresServerStatus => 'Trạng thái Server';

  @override
  String get postgresNoServer =>
      'Không phát hiện PostgreSQL server nào (local hoặc Docker)';

  @override
  String get postgresContainer => 'Container';

  @override
  String get postgresImage => 'Image';

  @override
  String get postgresService => 'Service';

  @override
  String get postgresPort => 'Port';

  @override
  String get postgresReady => 'Đang nhận kết nối';

  @override
  String get postgresNotReady => 'Không phản hồi';

  @override
  String get postgresContainerRunning => 'Đang chạy';

  @override
  String get postgresContainerStopped => 'Đã dừng';

  @override
  String get postgresSetupDocker => 'Thiết lập PostgreSQL Docker';

  @override
  String get postgresSetupTitle => 'Thiết lập PostgreSQL Docker';

  @override
  String get postgresSetupSubtitle =>
      'Tạo dự án PostgreSQL Docker với docker-compose.';

  @override
  String get postgresSetupBaseDir => 'Thư mục gốc';

  @override
  String get postgresSetupFolderName => 'Tên thư mục';

  @override
  String get postgresSetupContainerName => 'Tên container';

  @override
  String get postgresSetupImage => 'Docker image';

  @override
  String get postgresSetupUser => 'Tên người dùng DB';

  @override
  String get postgresSetupPassword => 'Mật khẩu DB';

  @override
  String get postgresSetupDbName => 'Database mặc định';

  @override
  String get postgresSetupPort => 'Port máy chủ';

  @override
  String get postgresSetupNetwork => 'Docker network';

  @override
  String postgresSetupSuccess(String path) {
    return 'Đã tạo PostgreSQL Docker project tại $path';
  }

  @override
  String get importPython => 'Nhập Python';

  @override
  String get importPythonTitle => 'Chọn file thực thi Python';

  @override
  String get importPythonFilter =>
      'File thực thi Python|python3*;python*;python.exe';

  @override
  String get importPythonInvalid => 'Không phải file thực thi Python hợp lệ';

  @override
  String get importPythonDuplicate => 'Python này đã có trong danh sách';

  @override
  String importPythonSuccess(String version) {
    return 'Đã thêm Python $version';
  }

  @override
  String get installVscode => 'Cài đặt VSCode';

  @override
  String get installVscodeSubtitle =>
      'Visual Studio Code chưa được cài đặt. Cài đặt để mở dự án trực tiếp từ ứng dụng.';

  @override
  String get envSetupTitle => 'Môi trường';

  @override
  String get envSetupSubtitle =>
      'Kiểm tra và cài đặt các yêu cầu để phát triển Odoo.';

  @override
  String get envGit => 'Git';

  @override
  String get envGitDesc =>
      'Quản lý phiên bản — cần thiết để clone mã nguồn Odoo.';

  @override
  String get envDocker => 'Docker';

  @override
  String get envDockerDesc =>
      'Nền tảng container cho nginx reverse proxy và PostgreSQL.';

  @override
  String get envPython => 'Python';

  @override
  String get envPythonDesc =>
      'Runtime cần thiết cho Odoo. Khuyến nghị Python 3.10+.';

  @override
  String envPythonVersions(int count) {
    return 'Tìm thấy $count phiên bản';
  }

  @override
  String get envNginx => 'Nginx';

  @override
  String get envNginxDesc =>
      'Reverse proxy cho domain HTTPS phát triển cục bộ.';

  @override
  String get envNginxConfigured => 'Đã cấu hình';

  @override
  String get envNginxNotConfigured => 'Chưa cấu hình';

  @override
  String get envVscode => 'VSCode';

  @override
  String get envVscodeDesc =>
      'Trình soạn thảo khuyến nghị với hỗ trợ debug Odoo.';

  @override
  String get envCheckAll => 'Kiểm tra tất cả';

  @override
  String get envAllGood => 'Tất cả yêu cầu đã sẵn sàng!';

  @override
  String envSomeIssues(int count) {
    return '$count mục cần chú ý';
  }

  @override
  String get installed => 'Đã cài đặt';

  @override
  String get notInstalled => 'Chưa cài đặt';

  @override
  String get gitInstallTitle => 'Cài đặt Git';

  @override
  String get gitInstallSubtitle => 'Git cần thiết để clone mã nguồn Odoo.';

  @override
  String get gitInstallMacNote =>
      'Trên macOS, thao tác này sẽ mở trình cài đặt Xcode Command Line Tools.';

  @override
  String get envAutoSetup => 'Cài đặt tự động';

  @override
  String get envRestartRequired => 'Cần khởi động lại';

  @override
  String get envRestartMessage =>
      'WSL đã được cài đặt. Vui lòng khởi động lại máy tính, sau đó chạy Cài đặt tự động lần nữa để tiếp tục cài Docker.';

  @override
  String get envRestartNow => 'Khởi động lại ngay';

  @override
  String get projectInfo => 'Thông tin dự án';

  @override
  String get projectInfoDomain => 'Domain';

  @override
  String get projectInfoNginxNotSetup => 'Chưa cấu hình';

  @override
  String get projectInfoDbName => 'Tên Database';

  @override
  String get projectInfoDbNameHint => 'VD: mydb';

  @override
  String get createDatabase => 'Tạo Database';

  @override
  String get creatingDatabase => 'Đang tạo...';

  @override
  String dbCreated(String name) {
    return 'Database \"$name\" đã tạo thành công!';
  }

  @override
  String dbFailed(String error) {
    return 'Tạo database thất bại: $error';
  }

  @override
  String get noPostgresContainer =>
      'Không có PostgreSQL Docker container đang chạy';

  @override
  String get dbHostNotSet =>
      'odoo.conf không có db_host nên Odoo sẽ tìm PostgreSQL cài trực tiếp trên máy, không phải Docker container. Muốn dùng container, hãy đặt db_host = localhost.';

  @override
  String dbOnOtherServer(String name, int port) {
    return 'Port $port dẫn tới một PostgreSQL khác, không phải Docker container, và ở đó đã có database \"$name\" chứa dữ liệu. Database đó không bị thay đổi; database trong container vẫn trống. Hãy dừng server kia (hoặc SSH tunnel), hoặc đổi port của container.';
  }

  @override
  String dbOdooCannotOpen(String error) {
    return 'Chưa khởi tạo database vì Python của Odoo không mở được nó bằng cấu hình trong odoo.conf: $error. Hãy kiểm tra user, mật khẩu, và xem có PostgreSQL nào khác dùng cùng port không.';
  }

  @override
  String get dbNameInvalid =>
      'Tên database chỉ được dùng chữ không dấu, chữ số, \"_\", \"-\" và \".\" (tối đa 63 ký tự, không bắt đầu bằng \"-\" hoặc \".\").';

  @override
  String get odooConfDbFixedByLaunchJson =>
      'Đã cập nhật odoo.conf, nhưng .vscode/launch.json đang đặt sẵn database (-d hoặc --db-filter) và được ưu tiên hơn';

  @override
  String get noDatabases => 'Máy chủ PostgreSQL này chưa có database nào';

  @override
  String noPostgresContainerOnPort(int port) {
    return 'Không có PostgreSQL Docker container nào đang chạy ở port $port, là db_port của project này';
  }

  @override
  String dbHostRemote(String host) {
    return 'Database của project này nằm trên máy chủ $host. App chỉ quản lý được database trong Docker container trên máy này.';
  }

  @override
  String dbExistsNotEmpty(String name) {
    return 'Database \"$name\" đã có dữ liệu. Chưa thay đổi gì: khởi tạo lại sẽ ghi đè cấu hình và mật khẩu admin. Hãy chọn nó bằng \"Chọn Database\", hoặc nhập tên khác.';
  }

  @override
  String get odooConfDbLineMissing =>
      'Chưa đổi odoo.conf: file không có dòng db_name hoặc dbfilter';

  @override
  String get odooConfDbOutsideProject =>
      'Chưa đổi odoo.conf: server dùng file nằm ngoài thư mục project. Hãy tự sửa db_name trong file đó.';

  @override
  String odooConfReadFailed(String error) {
    return 'Không đọc được port trong odoo.conf: $error';
  }

  @override
  String listDatabasesFailed(String error) {
    return 'Không đọc được danh sách database: $error';
  }

  @override
  String get saved => 'Đã lưu';

  @override
  String get gitSettingsTitle => 'Cấu hình GitHub';

  @override
  String get gitSettingsDescription =>
      'Token và organization cho script git-repositories (dùng trong Odoo projects)';

  @override
  String get gitToken => 'GitHub Token';

  @override
  String get gitOrg => 'Organization';

  @override
  String get gitOrgHint => 'VD: my-org';

  @override
  String workspaceViewTitle(String name) {
    return 'Workspace — $name';
  }

  @override
  String get workspaceView => 'Quản lý Workspace';

  @override
  String get workspaceViewScanning => 'Đang quét repositories...';

  @override
  String get workspaceViewNoRepos =>
      'Không tìm thấy git repository trong addons/';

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
    return '$count thay đổi';
  }

  @override
  String workspaceViewBehind(int count) {
    return '$count phía sau';
  }

  @override
  String workspaceViewAhead(int count) {
    return '$count phía trước';
  }

  @override
  String get workspaceViewNewBranch => 'Tên nhánh mới';

  @override
  String get workspaceViewCreateBranch => 'Tạo nhánh';

  @override
  String get workspaceViewFetching => 'Đang fetch...';

  @override
  String get workspaceViewPulling => 'Đang pull...';

  @override
  String get workspaceViewPushing => 'Đang push...';

  @override
  String get workspaceViewSwitching => 'Đang chuyển...';

  @override
  String get closeBehavior => 'Khi đóng cửa sổ';

  @override
  String get closeBehaviorExit => 'Thoát app';

  @override
  String get closeBehaviorTray => 'Thu nhỏ vào system tray';

  @override
  String get newWindow => 'New Window';

  @override
  String get quitAll => 'Quit All';

  @override
  String get trayShow => 'Hiện';

  @override
  String get trayQuit => 'Thoát';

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
    return '$count commit trên branch chưa publish';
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
    return '$count commit chưa có trên remote nào: xóa là mất, trừ khi nhánh khác có giữ';
  }

  @override
  String get gitBranchStaleUnknown =>
      'Không kiểm tra được commit của nhánh này đã có trên remote chưa';

  @override
  String get gitBranchNoneStale =>
      'Không có nhánh cũ nào: trừ nhánh đang checkout, mọi nhánh đang theo một nhánh remote thì nhánh remote đó vẫn còn.';

  @override
  String gitBranchOnlyCopy(int count, String branch) {
    return '$count commit chỉ có trên \"$branch\". Xóa cả ở máy này lẫn trên remote là mất hẳn.';
  }

  @override
  String gitBranchPRUnknown(String branch) {
    return 'Không kiểm tra được \"$branch\" có pull request đang mở hay không.';
  }

  @override
  String gitBranchCopiesUnknown(String branch, String reason) {
    return 'Không kiểm tra được nhánh khác có giữ các commit của \"$branch\" hay không, có thể mất: $reason';
  }

  @override
  String gitBranchFetchFailed(String reason) {
    return 'Không cập nhật được từ remote nên thông tin về remote đang hiện có thể đã cũ: $reason';
  }

  @override
  String get gitBranchShallow =>
      'Shallow clone: không liệt kê các nhánh khác của remote.';

  @override
  String gitMergeInto(String source, String target) {
    return 'Merge $source into $target';
  }

  @override
  String gitMergeIntoCurrentDesc(String current, String source) {
    return 'Cập nhật $current với code từ $source';
  }

  @override
  String gitMergeIntoTargetDesc(String current, String target) {
    return 'Đẩy code $current sang $target';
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
  String get prGhNoToken => 'Chưa cấu hình GitHub Token';

  @override
  String get prGhNoTokenDesc =>
      'Để tạo pull request, bạn cần thêm tài khoản GitHub\nvới Personal Access Token trong Settings > Git.\n\nToken cần quyền \'repo\'.';

  @override
  String get prGhGoToGitSettings => 'Đi tới Git Settings';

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
      'Tạo GitHub repo cho các module local chưa có git';

  @override
  String get publishModulesNoModules => 'Tất cả module trong addons/ đã có git';

  @override
  String get publishModulesNoOrg =>
      'Chưa cấu hình git organization. Vui lòng chỉnh sửa project và thiết lập organization trước.';

  @override
  String get publishModulesNoToken =>
      'Không tìm thấy git token. Vui lòng cấu hình git account trong Settings > Git.';

  @override
  String get publishModulesScanning => 'Đang quét module local...';

  @override
  String get publishModulesCreating => 'Đang tạo repo...';

  @override
  String publishModulesSuccess(String name) {
    return 'Đã publish thành công $name';
  }

  @override
  String publishModulesFailed(String name, String error) {
    return 'Publish $name thất bại: $error';
  }

  @override
  String get publishModulesSelect => 'Chọn module để publish';

  @override
  String get publishModulesUnfinished => 'Chưa xong: hãy publish lại';

  @override
  String get publishModulesOtherRepo => 'thư mục này đã là một git repo riêng';

  @override
  String get publishModulesPublish => 'Publish';

  @override
  String publishModulesCreatingRepo(String name) {
    return 'Đang tạo repo: $name';
  }

  @override
  String get shortcutsTitle => 'Phím tắt';

  @override
  String get shortcutsSubtitle =>
      'Tùy chỉnh phím tắt cho các thao tác trong app.';

  @override
  String get shortcutsChange => 'Thay đổi';

  @override
  String get shortcutsReset => 'Khôi phục mặc định';

  @override
  String get shortcutsResetAll => 'Khôi phục tất cả';

  @override
  String get shortcutsCaptureTitle => 'Đặt phím tắt';

  @override
  String shortcutsCaptureFor(String action) {
    return 'Nhấn tổ hợp phím cho \"$action\":';
  }

  @override
  String get shortcutsCaptureHint => 'Nhấn tổ hợp phím...';

  @override
  String get shortcutsInvalidHint =>
      'Phải có ít nhất một phím bổ trợ (Ctrl, Cmd, Shift hoặc Alt).';

  @override
  String get discardSelected => 'Discard Selected';

  @override
  String get discardTitle => 'Discard Changes';

  @override
  String get discardAction => 'Discard';

  @override
  String discardConfirmMessage(int count) {
    return 'Các file sau sẽ bị discard ($count file):';
  }

  @override
  String get discardWarning => 'Hành động này không thể hoàn tác.';

  @override
  String discardUntrackedWarning(int count) {
    return '$count file mới sẽ bị xóa vĩnh viễn khỏi ổ đĩa.';
  }

  @override
  String discardFolderWarning(int count) {
    return '$count thư mục mới sẽ bị xóa vĩnh viễn cùng mọi thứ bên trong, trừ các file bị git bỏ qua (ignored).';
  }

  @override
  String errorPrefix(String error) {
    return 'Lỗi: $error';
  }

  @override
  String updateUpToDate(String version) {
    return 'v$version — đã là phiên bản mới nhất';
  }

  @override
  String get selectDatabase => 'Chọn Database';

  @override
  String get databaseSection => 'Database';

  @override
  String get importDatabase => 'Import Database';

  @override
  String get gitRepositoriesSection => 'Git Repositories';

  @override
  String get noGitAccountsConfigured =>
      'Chưa cấu hình tài khoản Git. Thêm tại Settings > Git.';

  @override
  String get entryMissing =>
      'Mục này không còn trong danh sách nên thay đổi chưa được lưu. Có thể một cửa sổ khác đã gỡ nó.';

  @override
  String get entryConfigUnreadable =>
      'App không đọc được file cấu hình nên thay đổi chưa được lưu.';

  @override
  String nginxAlreadyLinked(String subdomain) {
    return 'Một cửa sổ khác đã liên kết mục này với subdomain \"$subdomain\" nên không có gì thay đổi.';
  }

  @override
  String folderTaken(String path) {
    return '$path đã tồn tại và không trống nên không có gì thay đổi.';
  }

  @override
  String folderTakenUse(String action) {
    return 'Để dùng thư mục đó, hãy đóng hộp thoại này và chọn \"$action\".';
  }

  @override
  String get folderTakenOtherName =>
      'Hãy nhập tên khác hoặc chọn thư mục khác.';

  @override
  String get folderTakenPostgres =>
      'Nếu đó là project PostgreSQL, hãy khởi động bằng lệnh \"docker compose up -d\" trong thư mục đó. Nếu không, hãy chọn thư mục gốc khác.';

  @override
  String postgresStartFailed(String path, String error) {
    return 'Đã tạo các file trong $path nhưng container không khởi động được: $error';
  }

  @override
  String get postgresStartRetry =>
      'Hãy xử lý nguyên nhân, đổi port nếu cần, rồi tạo lại.';

  @override
  String postgresActionFailed(String error) {
    return 'Lệnh PostgreSQL thất bại: $error';
  }

  @override
  String get folderNameInvalid => 'Hãy nhập tên thư mục không chứa / hoặc \\.';

  @override
  String folderKept(String path) {
    return 'Vẫn giữ $path vì app không xác định được project đã được lưu hay chưa.';
  }

  @override
  String postgresDockerUnreachable(String error) {
    return 'Docker không phản hồi nên chưa tạo gì: $error';
  }

  @override
  String postgresContainerExists(String name, String folder) {
    return 'Chưa tạo gì vì sẽ thay thế container \"$name\" đang có (thư mục: $folder). Hãy khởi động container đó, hoặc xóa nó trước nếu không cần nữa.';
  }

  @override
  String venvNotDeletedNoVenv(String path) {
    return 'Chưa xóa: $path không phải môi trường ảo (không có pyvenv.cfg).';
  }

  @override
  String venvNotDeleted(String path, String entries) {
    return 'Chưa xóa: $path còn chứa file không thuộc môi trường ảo: $entries';
  }

  @override
  String venvScanFailed(String error) {
    return 'Quét thất bại: $error';
  }

  @override
  String nginxFolderNotDeleted(String path) {
    return 'Chưa xóa gì và vẫn giữ cài đặt: $path không có đủ nginx.conf và conf.d.';
  }

  @override
  String nginxLeftBehind(String domain) {
    return 'Nginx đã được cấu hình cho $domain và vẫn còn nguyên.';
  }

  @override
  String get entryPathTaken =>
      'Thư mục này đã có trong danh sách nên không có gì thay đổi.';

  @override
  String get gitAccountNameTaken => 'Đã có tài khoản khác dùng tên này.';

  @override
  String get gitAccountMissing =>
      'Tài khoản này không còn trong file cấu hình nên không có gì thay đổi. Có thể một cửa sổ khác đã xóa hoặc đổi tên nó.';

  @override
  String get gitAccountsUnreadable =>
      'App không đọc được mục \"gitAccounts\" trong file cấu hình odoo_auto_config.json. Tài khoản của bạn vẫn còn trong file đó. Hãy sửa mục này trong file; trước khi sửa xong, bạn chưa thể thay đổi tài khoản ở đây.';

  @override
  String get demoData => 'Demo data';

  @override
  String clonedAndAdded(String name) {
    return 'Đã clone và thêm \"$name\"';
  }

  @override
  String clonedIntoWorkspace(String repo, String key) {
    return 'Đã clone \"$repo\" vào \"$key\"';
  }

  @override
  String get runOdooServer => 'Chạy Odoo server & mở trình duyệt';

  @override
  String odooServerTitle(String name) {
    return 'Odoo Server — $name';
  }

  @override
  String get odooLaunchConfigMissing =>
      'Không tìm thấy Python interpreter hoặc odoo-bin. Kiểm tra .vscode/launch.json.';

  @override
  String get serverStatusStarting => 'Đang khởi động…';

  @override
  String get serverStatusRunning => 'Đang chạy';

  @override
  String get serverStatusStopped => 'Đã dừng';

  @override
  String get serverStatusError => 'Lỗi';

  @override
  String get serverStatusIdle => 'Chưa chạy';

  @override
  String get stopServer => 'Dừng';

  @override
  String get restartServer => 'Khởi động lại';

  @override
  String get clearLogs => 'Xóa log';
}
