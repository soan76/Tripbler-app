# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

공통 지침은 Codex와 함께 쓰는 `AGENTS.md`에서 관리한다. 내용은 그 파일에 추가하고, 이 파일에는 Claude 전용 내용만 둔다.

@AGENTS.md

## 백엔드 작업
- 백엔드(`backend/`) 작업은 Claude를 `backend/` 폴더에서 실행한다. 그래야 `backend/CLAUDE.md`와 `backend/.claude/`의 서브에이전트(`security-reviewer` 포함)·훅이 적용된다. 저장소 루트에서 실행하면 앱용 설정만 적용된다.

## 서브에이전트 사용
- 공통 사용 원칙은 `AGENTS.md`의 "서브에이전트 사용"을 따른다.
- `code-inspector`는 Sonnet 모델로 실행한다. 에이전트 정의를 불러오지 못해 범용 에이전트로 대신 실행할 때도 `model: sonnet`을 지정한다.

## 커밋
- Claude가 만들거나 작성을 도운 커밋은 메시지 끝에 빈 줄을 두고 공동 작성자 줄을 넣는다. 이름에는 작업한 모델 이름을 쓰고, 이메일은 항상 `noreply@anthropic.com`을 쓴다(GitHub는 이 이메일로 공동 작성자를 표시한다).
  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  ```
- 이미 푸시한 커밋에 이 줄을 넣으려고 기록을 다시 쓰지 않는다.
