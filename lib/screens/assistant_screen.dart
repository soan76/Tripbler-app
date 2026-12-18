import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../presentation/assistant/assistant_phrases.dart';
import '../providers/assistant/assistant_provider.dart';
import '../providers/auth/auth_provider.dart';
import '../providers/tab_provider.dart';
import '../widgets/assistant/assistant_bubble_view.dart';
import '../widgets/assistant/assistant_input_bar.dart';
import '../widgets/assistant/assistant_pending_actions.dart';
import 'auth/login_screen.dart';

/// AI 집사 화면(하단 메뉴 AI 버튼). 표시와 입력만 맡고, 요청·지시 실행은 [AssistantNotifier]가 한다.
class AssistantScreen extends ConsumerStatefulWidget {
  const AssistantScreen({super.key});

  @override
  ConsumerState<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends ConsumerState<AssistantScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text;
    // 응답·위치를 기다리는 동안에는 보내지 않고 입력란의 글을 그대로 둔다.
    if (text.trim().isEmpty || ref.read(assistantProvider).isBusy) return;
    _controller.clear();
    ref.read(assistantProvider.notifier).sendText(text);
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      // 움직임 줄이기를 켠 사용자에게는 바로 옮긴다.
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(end);
        return;
      }
      _scroll.animateTo(
        end,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(authProvider.select((a) => a.isAuthenticated));
    final state = ref.watch(assistantProvider);
    final notifier = ref.read(assistantProvider.notifier);

    ref.listen(assistantProvider, (previous, next) {
      // 기다리는 동안 새로 쓴 글은 덮어쓰지 않는다. 이때 보내지 못한 문장은 실패 말풍선의
      // 다시 시도 버튼으로 보낼 수 있다(다시 보내도 소용없는 실패는 제외).
      if (previous?.draftRevision != next.draftRevision &&
          next.draftToRestore != null &&
          _controller.text.isEmpty) {
        _controller.text = next.draftToRestore!;
      }
      if (previous?.bubbles.length != next.bubbles.length ||
          previous?.isBusy != next.isBusy ||
          previous?.pending != next.pending) {
        _scrollToEnd();
      }
    });

    if (!signedIn) {
      return const _SignInPrompt();
    }

    final pending = state.pending;

    return Padding(
      // 하단 메뉴(가운데 점)가 입력란을 가리지 않게 띄운다.
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 72),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: state.bubbles.isEmpty
                  ? null
                  : notifier.startNewConversation,
              icon: const Icon(Icons.add_comment_outlined, size: 18),
              label: const Text('새 대화'),
            ),
          ),
          Expanded(
            child: state.bubbles.isEmpty
                ? const _EmptyPrompt()
                : ListView(
                    controller: _scroll,
                    children: [
                      for (final bubble in state.bubbles)
                        AssistantBubbleView(
                          key: ValueKey(bubble.id),
                          bubble: bubble,
                          enabled: !state.isBusy,
                          onRetry: notifier.retry,
                          onOpenResult: notifier.openDeferredResult,
                          onOpenTab: ref.read(tabProvider.notifier).selectTab,
                        ),
                      // 선택지는 질문 말풍선 바로 아래에 붙여 함께 스크롤한다.
                      // 버튼이 많거나 글자가 커도 입력란을 밀어내지 않는다.
                      if (pending != null)
                        AssistantPendingActions(
                          pending: pending,
                          enabled: !state.isBusy,
                          onChoose: notifier.choose,
                          onSendLocation: notifier.sendLocation,
                        ),
                      if (state.isBusy)
                        _BusyIndicator(
                          label: state.isLocating
                              ? '현재 위치를 확인하고 있어요'
                              : AssistantPhrases.sending,
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 8),
          AssistantInputBar(
            controller: _controller,
            // 위치를 찾는 동안에도 취소할 수 있게 취소 버튼을 보인다.
            isSending: state.isBusy,
            enabled: !state.isLocating,
            onSend: _send,
            onCancel: notifier.cancel,
          ),
        ],
      ),
    );
  }
}

/// 첫 화면: 무엇을 부탁할 수 있는지 알려 준다. 큰 글자에서도 잘리지 않게 스크롤한다.
class _EmptyPrompt extends StatelessWidget {
  const _EmptyPrompt();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '무엇을 도와드릴까요?',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '장소 찾기, 환율 계산, 번역을 말씀해 주세요.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// 응답·위치를 기다리는 동안의 진행 문구. 결과를 미리 말하지 않는다.
class _BusyIndicator extends StatelessWidget {
  const _BusyIndicator({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    // 낭독기가 진행 문구를 바로 읽도록 알림 영역으로 둔다.
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 비로그인: 집사는 로그인해야 쓸 수 있다.
class _SignInPrompt extends StatelessWidget {
  const _SignInPrompt();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 72),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'AI 집사는 로그인 후 쓸 수 있어요',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
              ),
              child: const Text('로그인'),
            ),
          ],
        ),
      ),
    );
  }
}
