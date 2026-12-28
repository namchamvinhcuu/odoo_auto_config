// Các dòng log sau một lần commit, chung cho bốn dialog: người dùng phải đọc được vì sao
// chưa có gì được commit, và phải làm gì.

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:odoo_auto_config/l10n/app_localizations.dart';
import 'package:odoo_auto_config/services/git_commit_service.dart';
import 'package:odoo_auto_config/widgets/commit_log.dart';

const _green = '\x1B[0;32m', _yellow = '\x1B[0;33m', _red = '\x1B[0;31m';

void main() {
  const outcomes = {
    'done': CommitOutcome(),
    'conflicts': CommitOutcome(
        refusal: CommitRefusal.conflicts, files: ['a', 'my b']),
    'partial merge': CommitOutcome(
        refusal: CommitRefusal.partialMerge, files: ['a', 'my b']),
    'blocked':
        CommitOutcome(refusal: CommitRefusal.blocked, files: ['a', 'my b']),
    'outdated':
        CommitOutcome(refusal: CommitRefusal.outdated, files: ['a', 'my b']),
    'nothing': CommitOutcome(refusal: CommitRefusal.nothing),
    'failed': CommitOutcome(exitCode: 128),
  };
  const texts = {
    'en': {
      'done': '[+] Committed successfully!',
      'conflicts':
          '[-] Nothing committed, these files still have a conflict: a, my b. '
              'Resolve it and tick them, or run git add on them in a terminal.',
      'partial merge':
          '[-] Nothing committed: a merge is in progress and can only be '
              'committed as a whole. Staged but not ticked: a, my b. Tick them '
              'too, or unstage them.',
      'blocked':
          '[-] Nothing committed: these deletions have to be committed too, '
              'something new has their place: a, my b. Tick them as well.',
      'outdated':
          '[-] Nothing committed, these files have changed since the list was '
              'read: a, my b. Refresh the list.',
      'nothing': '[-] No changes to commit',
      'failed': '[-] Commit failed with exit code 128',
    },
    'vi': {
      'done': '[+] Commit thành công!',
      'conflicts':
          '[-] Chưa commit gì, các file này còn xung đột: a, my b. Hãy xử lý '
              'xung đột rồi tick chọn, hoặc chạy git add cho chúng trong '
              'terminal.',
      'partial merge':
          '[-] Chưa commit gì: đang merge dở, chỉ commit được toàn bộ. File đã '
              'stage nhưng chưa tick: a, my b. Hãy tick cả chúng, hoặc bỏ '
              'stage.',
      'blocked':
          '[-] Chưa commit gì: phải commit cả phần xóa này vì đã có thứ mới '
              'chiếm chỗ: a, my b. Hãy tick thêm chúng.',
      'outdated':
          '[-] Chưa commit gì, các file này đã thay đổi từ lúc đọc danh sách: '
              'a, my b. Hãy tải lại danh sách.',
      'nothing': '[-] Không có thay đổi để commit',
      'failed': '[-] Commit thất bại với mã thoát 128',
    },
    'ko': {
      'done': '[+] 커밋 성공!',
      'conflicts': '[-] 커밋하지 않았습니다. 충돌이 남아 있는 파일: a, my b. 충돌을 '
          '해결하고 선택하거나 터미널에서 git add를 실행하세요.',
      'partial merge': '[-] 커밋하지 않았습니다. 병합이 진행 중이라 전체만 커밋할 수 '
          '있습니다. 스테이지되었지만 선택되지 않은 파일: a, my b. 함께 선택하거나 '
          '스테이지를 해제하세요.',
      'blocked': '[-] 커밋하지 않았습니다. 새 항목이 자리를 차지했으므로 다음 삭제도 '
          '함께 커밋해야 합니다: a, my b. 함께 선택하세요.',
      'outdated': '[-] 커밋하지 않았습니다. 목록을 읽은 후 변경된 파일: a, my b. '
          '목록을 새로고침하세요.',
      'nothing': '[-] 커밋할 변경 사항이 없습니다',
      'failed': '[-] 커밋이 종료 코드 128(으)로 실패했습니다',
    },
  };

  texts.forEach((locale, lines) {
    test('one line for each outcome ($locale)', () {
      final l10n = lookupAppLocalizations(Locale(locale));
      expect({
        for (final MapEntry(:key, :value) in outcomes.entries)
          key: commitResultLines(l10n, value).single,
      }, {
        for (final MapEntry(:key, :value) in lines.entries)
          key: '${value.startsWith('[+]') ? _green : _red}$value\x1B[0m',
      });
    });
  });

  const nested = {
    'en': 'd/ is left out, there is another git repository in it.',
    'vi': 'Bỏ qua d/ vì bên trong có một git repo khác.',
    'ko': 'd/ 안에 다른 git 저장소가 있어 제외했습니다.',
  };
  nested.forEach((locale, text) {
    test('folders that are left out come before the result ($locale)', () {
      final l10n = lookupAppLocalizations(Locale(locale));
      for (final outcome in const [
        CommitOutcome(nestedRepos: ['c/', 'd/']),
        CommitOutcome(refusal: CommitRefusal.nothing, nestedRepos: ['c/', 'd/']),
        CommitOutcome(exitCode: 1, nestedRepos: ['c/', 'd/']),
      ]) {
        final lines = commitResultLines(l10n, outcome);
        expect(lines, hasLength(3));
        expect(lines[0], contains('c/'));
        expect(lines[1], '$_yellow[!] $text\x1B[0m');
      }
    });
  });

  const leftOut = {
    'en': 'Not in this commit: a, my b',
    'vi': 'Không nằm trong commit này: a, my b',
    'ko': '이 커밋에 포함되지 않음: a, my b',
  };
  leftOut.forEach((locale, text) {
    test('what is still changed comes after the result ($locale)', () {
      final l10n = lookupAppLocalizations(Locale(locale));
      final lines = commitResultLines(l10n,
          const CommitOutcome(nestedRepos: ['c/'], leftOut: ['a', 'my b']));
      expect(lines, hasLength(3));
      expect(lines[0], contains('c/'));
      expect(lines[1], startsWith('$_green[+] '));
      expect(lines[2], '$_yellow[!] $text\x1B[0m');
    });
  });

  test('committed only without a refusal and without a failure', () {
    expect({
      for (final MapEntry(:key, :value) in outcomes.entries)
        if (value.committed) key,
    }, {'done'});
  });
}
