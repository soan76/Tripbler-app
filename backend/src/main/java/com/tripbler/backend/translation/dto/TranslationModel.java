package com.tripbler.backend.translation.dto;

/**
 * 글 번역 모델.
 *
 * @param id 번역 요청의 {@code modelId}로 보내는 값
 * @param name 화면에 보일 이름
 * @param provider 제공자(gemini, gpt, google). 앱이 마크를 고르는 데 쓴다.
 */
public record TranslationModel(String id, String name, String provider) {
}
