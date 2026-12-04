import '../../models/duty_free/duty_free_codes.dart';
import '../../models/duty_free/duty_free_rules.dart';

/// 주류·담배 나이 기준 판정 결과.
enum AgeEligibility {
  /// 기준을 넘어 별도 면세를 받는다.
  eligible,

  /// 기준에 못 미쳐 별도 면세가 없다.
  ineligible,

  /// 출생 연도를 넣지 않았다.
  needsBirthYear,

  /// 귀국일이 없어 입국 연도를 몰라 판정할 수 없다.
  needsReturnDate,

  /// 규칙의 나이 기준을 앱이 계산하지 못한다.
  unsupportedBasis;

  bool get known => this == eligible || this == ineligible;
}

/// 출생 연도 기준 나이 판정(관세법 시행규칙 제48조 제3항: 19세가 되는 해의 1월 1일을 맞은
/// 사람은 19세 미만에서 제외). 입국 연도 − 출생 연도 ≥ 기준이면 자격이 있다.
///
/// 귀국일이 없으면 현재 연도를 입국 연도로 가정하지 않는다. 입국은 여행 시작 연도 이후이므로,
/// 시작 연도에 자격이 있으면 그 뒤 어느 해에 입국해도 자격이 있다. 아니면 귀국일이 필요하다
/// (설계 11-2).
AgeEligibility judgeAge({
  required DutyFreeRules rules,
  required int? birthYear,
  required DateTime travelStartedAt,
  required DateTime? returnDate,
}) {
  if (rules.ageBasis != DutyFreeCodes.birthYearBasis) {
    return AgeEligibility.unsupportedBasis;
  }
  if (birthYear == null) return AgeEligibility.needsBirthYear;
  bool eligibleIn(int year) => year - birthYear >= rules.minimumAge;
  if (returnDate != null) {
    return eligibleIn(returnDate.year)
        ? AgeEligibility.eligible
        : AgeEligibility.ineligible;
  }
  return eligibleIn(travelStartedAt.year)
      ? AgeEligibility.eligible
      : AgeEligibility.needsReturnDate;
}
