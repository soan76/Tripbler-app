import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/translation/offline_language_packs_provider.dart';
import '../../services/offline_photo_translation.dart';

/// 오프라인 언어팩 대화상자를 띄운다.
Future<void> showOfflineLanguagePacks(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _LanguagePacksDialog(),
);

class _LanguagePacksDialog extends ConsumerWidget {
  const _LanguagePacksDialog();

  // 내려받기는 ML Kit 기본값이라 Wi-Fi에서만 시작한다.
  static const String _notice =
      '인터넷이 없을 때 번역하려면 미리 내려받아 주세요. 내려받으려면 Wi-Fi가 필요해요.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packs = ref.watch(offlineLanguagePacksProvider);
    final installed = packs.installed;
    return AlertDialog(
      title: const Text('오프라인 언어팩'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(_notice),
            const SizedBox(height: 8),
            if (packs.busy) const LinearProgressIndicator(),
            for (final entry in OfflinePhotoTranslation.languages.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(entry.value),
                trailing: entry.key == 'en'
                    ? const Text('기본 제공')
                    : TextButton(
                        onPressed:
                            packs.busy || !installed.containsKey(entry.key)
                            ? null
                            : () => ref
                                  .read(offlineLanguagePacksProvider.notifier)
                                  .change(
                                    entry.key,
                                    install: installed[entry.key] != true,
                                  ),
                        child: Text(
                          installed[entry.key] == true ? '삭제' : '다운로드',
                        ),
                      ),
              ),
            if (packs.message case final message?) Text(message),
            if (!packs.busy && packs.hasUnchecked)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () =>
                      ref.read(offlineLanguagePacksProvider.notifier).recheck(),
                  child: const Text('다시 확인'),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('닫기'),
        ),
      ],
    );
  }
}
