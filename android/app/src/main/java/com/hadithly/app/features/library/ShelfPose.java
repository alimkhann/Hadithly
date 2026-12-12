package com.hadithly.app.features.library;

public final class ShelfPose {
    private ShelfPose() {}
    static final float DEPTH = .255f;
    static final float FOCAL = 5.6f;
    static final float GAP = .016f;

    public static int wrap(int slot, int count) {
        return Math.floorMod(slot, count);
    }

    static float angle(float distance) {
        float x = Math.min(1f, Math.abs(distance) / 1.37f);
        return .24435f + (float) (Math.PI * .5 - .24435) * x * x * (3f - 2f * x);
    }

    // Match the local camera in the vertex shader. Interval packing leaves room for real depth.
    private static float edge(float distance, int side) {
        float angle = angle(distance);
        float c = (float) Math.cos(angle), s = (float) Math.sin(angle);
        float x = side * .5f;
        float front = (x * c + DEPTH * .5f * s) / (1f - (DEPTH * .5f * c - x * s) / FOCAL);
        float back = (x * c - DEPTH * .5f * s) / (1f - (-DEPTH * .5f * c - x * s) / FOCAL);
        return side == 1 ? Math.max(front, back) : Math.min(front, back);
    }

    static float span(float distance) { return edge(distance, 1) - edge(distance, -1); }
    static float midpoint(float distance) { return (edge(distance, 1) + edge(distance, -1)) * .5f; }

    public static float center(int slot, float cursor) {
        int lower = (int) Math.floor(cursor);
        float fraction = cursor - lower;
        float a = span(fraction), b = span(1f - fraction), d = span(2f);
        float stride = (a + b) * .5f + GAP;
        float left = -fraction * stride, right = (1f - fraction) * stride;
        if (slot < lower) {
            float neighbor = span(1f + fraction);
            if (slot == lower - 1) return left - (a + neighbor) * .5f - GAP;
            return left - (a + d) * .5f - neighbor - 2f * GAP - (lower - slot - 2) * (d + GAP);
        }
        if (slot == lower) return left;
        if (slot == lower + 1) return right;
        float neighbor = span(2f - fraction);
        if (slot == lower + 2) return right + (b + neighbor) * .5f + GAP;
        return right + (b + d) * .5f + neighbor + 2f * GAP + (slot - lower - 3) * (d + GAP);
    }

    public static int settle(float start, float current, float pagesPerSecond) {
        float travel = current - start;
        float velocity = pagesPerSecond * travel < 0f ? 0f : pagesPerSecond;
        float advance = Math.max(-1.2f, Math.min(1.2f, velocity * .13f));
        int chosen = Math.round(current + advance);
        if (Math.abs(travel) > .28f && chosen == Math.round(start)) {
            return chosen + (travel > 0f ? 1 : -1);
        }
        return chosen;
    }
}
