package com.tripbler.backend.common.exception;

// 직전 실패 뒤 다시 시도를 멈춘 동안 바로 돌려주는 오류(예: 시간대 데이터 불러오기 실패 뒤 1분).
// 원래 실패는 그 순간 ERROR로 남았으므로, GlobalExceptionHandler는 이 오류를 요청마다 DEBUG로만 남긴다(스택 없음).
public class RetrySuppressedException
    extends BusinessException {

    public RetrySuppressedException(ErrorCode errorCode) {
        super(errorCode);
    }
}
