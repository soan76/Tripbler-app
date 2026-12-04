package com.tripbler.backend.dutyfree.controller;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.tripbler.backend.dutyfree.dto.DutyFreeRulesResponse;
import com.tripbler.backend.dutyfree.service.DutyFreeRulesService;

import jakarta.validation.constraints.Pattern;

@RestController
@RequestMapping("/api/v1/duty-free")
public class DutyFreeRulesController {

    private final DutyFreeRulesService dutyFreeRulesService;

    public DutyFreeRulesController(
        DutyFreeRulesService dutyFreeRulesService
    ) {
        this.dutyFreeRulesService = dutyFreeRulesService;
    }

    /** 입국 나라(country)의 면세 규칙. 지금은 KR만 있다. */
    @GetMapping("/rules")
    public DutyFreeRulesResponse getRules(
        @RequestParam(defaultValue = "KR")
        @Pattern(
            regexp = "^[A-Za-z]{2}$",
            message = "나라 코드는 KR처럼 영문 2자리여야 합니다."
        )
        String country
    ) {
        return dutyFreeRulesService.getRules(country);
    }
}
