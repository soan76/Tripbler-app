package com.tripbler.backend.translation.dto;

import java.util.List;

/** 지금 고를 수 있는 AI 모델 목록. 하나도 없으면 빈 목록이다. */
public record TranslationModelsResponse(List<TranslationModel> models) {
}
