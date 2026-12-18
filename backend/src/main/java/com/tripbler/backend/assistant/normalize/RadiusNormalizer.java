package com.tripbler.backend.assistant.normalize;

/**
 * 말한 거리·도보 시간을 반경(m)으로 바꾼다. 도보는 분당 80m로 환산한 추정치다.
 * 말하지 않았으면 빈 값이고, 범위 밖이면 무시하지 않고 검증 실패로 알린다.
 */
public final class RadiusNormalizer {

    public static final int METERS_PER_WALKING_MINUTE = 80;
    public static final int MIN_RADIUS_METERS = 1;
    public static final int MAX_RADIUS_METERS = 50_000;
    public static final int MAX_WALKING_MINUTES = 120;

    /** @param walkingMinutes 도보 시간으로 말했으면 그 분, 아니면 null */
    public record Radius(int meters, Integer walkingMinutes) {
    }

    public sealed interface Result permits None, Valid, Invalid {
    }

    public record None() implements Result {
    }

    public record Valid(Radius radius) implements Result {
    }

    public record Invalid() implements Result {
    }

    private RadiusNormalizer() {
    }

    public static Result resolve(Integer radiusMeters, Integer walkingMinutes) {
        if (walkingMinutes != null) {
            if (walkingMinutes < 1 || walkingMinutes > MAX_WALKING_MINUTES) {
                return new Invalid();
            }
            return new Valid(new Radius(walkingMinutes * METERS_PER_WALKING_MINUTE, walkingMinutes));
        }
        if (radiusMeters != null) {
            if (radiusMeters < MIN_RADIUS_METERS || radiusMeters > MAX_RADIUS_METERS) {
                return new Invalid();
            }
            return new Valid(new Radius(radiusMeters, null));
        }
        return new None();
    }

    /** 두 좌표 사이의 직선거리(m, 하버사인). */
    public static double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
        double earthRadius = 6_371_000;
        double dLat = Math.toRadians(lat2 - lat1);
        double dLng = Math.toRadians(lng2 - lng1);
        double a = Math.sin(dLat / 2) * Math.sin(dLat / 2)
            + Math.cos(Math.toRadians(lat1)) * Math.cos(Math.toRadians(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
        return 2 * earthRadius * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
    }

    /** 결과가 반경 안에 있는지. 좌표가 없는 결과는 거리를 알 수 없어 뺀다. */
    public static boolean within(Double placeLat, Double placeLng, double originLat, double originLng, int meters) {
        return placeLat != null && placeLng != null
            && distanceMeters(originLat, originLng, placeLat, placeLng) <= meters;
    }
}
