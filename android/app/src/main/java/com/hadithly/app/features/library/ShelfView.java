package com.hadithly.app.features.library;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.SurfaceTexture;
import android.graphics.Typeface;
import android.view.MotionEvent;
import android.view.TextureView;
import android.view.VelocityTracker;
import android.view.ViewConfiguration;
import android.view.animation.DecelerateInterpolator;

public final class ShelfView extends TextureView implements TextureView.SurfaceTextureListener {
    public interface Listener {
        void selected(int index);
        void open(int index);
        void unavailable();
    }
    private final int slop;
    private final Listener listener;
    private String[] titles = {};
    private int[] covers = {};
    private String[] authoredTextures = {};
    private int[] clothColors = {};
    private Typeface spineTypeface = Typeface.DEFAULT;
    private ShelfRenderer renderer;
    private VelocityTracker tracker;
    private ValueAnimator glide;
    private float cursor, start, downX;
    private boolean rtl, dragged, animated;
    private int active;

    public ShelfView(Context context, Listener listener) {
        super(context);
        this.listener = listener;
        slop = ViewConfiguration.get(context).getScaledTouchSlop();
        setOpaque(false);
        setSurfaceTextureListener(this);
        setClickable(true);
    }

    public void bind(String[] titles, int[] covers, String[] authoredTextures, int[] clothColors, int selected, boolean rtl, boolean animated, Typeface spineTypeface) {
        if (titles.length == 0 || covers.length != titles.length || authoredTextures.length != titles.length || clothColors.length != titles.length) throw new IllegalArgumentException("Invalid catalog");
        this.animated = animated;
        boolean reload = this.titles != titles || this.covers != covers || this.authoredTextures != authoredTextures || this.clothColors != clothColors || !this.spineTypeface.equals(spineTypeface);
        if (!reload && this.rtl == rtl) return;
        this.rtl = rtl;
        if (reload) {
            cancelGlide();
            this.titles = titles;
            this.covers = covers;
            this.authoredTextures = authoredTextures;
            this.clothColors = clothColors;
            this.spineTypeface = spineTypeface;
            cursor = active = ShelfPose.wrap(selected, titles.length);
            if (renderer != null) renderer.catalog(titles, covers, authoredTextures, clothColors, spineTypeface, cursor, rtl);
        }
        update(cursor);
    }

    @Override public void onSurfaceTextureAvailable(SurfaceTexture texture, int width, int height) {
        renderer = new ShelfRenderer(getResources(), texture,
                () -> post(() -> { if (getSurfaceTexture() == texture) listener.unavailable(); }));
        renderer.resize(width, height);
        renderer.seek(cursor, rtl);
        renderer.catalog(titles, covers, authoredTextures, clothColors, spineTypeface, cursor, rtl);
        renderer.setVisible(isShown() && getWindowVisibility() == VISIBLE);
    }
    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture texture, int width, int height) {
        if (renderer != null) renderer.resize(width, height);
    }
    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture texture) {
        if (renderer == null) return true;
        renderer.release();
        renderer = null;
        return false;
    }
    @Override public void onSurfaceTextureUpdated(SurfaceTexture texture) {}

    public void stopMotion() {
        cancelGlide();
        recycleTracker();
        if (renderer != null) {
            renderer.setVisible(false);
            cursor = active;
            renderer.seek(cursor, rtl);
        }
    }

    @Override protected void onWindowVisibilityChanged(int visibility) {
        super.onWindowVisibilityChanged(visibility);
        if (visibility == VISIBLE && isShown()) {
            if (renderer != null) renderer.setVisible(true);
        } else {
            stopMotion();
        }
    }

    @Override protected void onDetachedFromWindow() {
        stopMotion();
        super.onDetachedFromWindow();
    }

    private void update(float position) {
        cursor = position;
        if (renderer != null) renderer.seek(cursor, rtl);
        int selected = ShelfPose.wrap(Math.round(cursor), titles.length);
        if (active != selected) {
            active = selected;
            listener.selected(selected);
        }
    }

    public void next(int offset) { glideTo(Math.round(cursor) + offset); }
    private void cancelGlide() {
        if (glide != null) glide.cancel();
        glide = null;
    }
    private void glideTo(int target) {
        cancelGlide();
        if (!animated || !ValueAnimator.areAnimatorsEnabled() || Math.abs(cursor - target) < .002f) {
            update(target);
            return;
        }
        glide = ValueAnimator.ofFloat(cursor, target);
        glide.setDuration(Math.round(210f + Math.min(1.4f, Math.abs(target - cursor)) * 145f));
        glide.setInterpolator(new DecelerateInterpolator(1.65f));
        glide.addUpdateListener(a -> update((Float) a.getAnimatedValue()));
        glide.start();
    }

    private float pitch() {
        return Math.max(80f * getResources().getDisplayMetrics().density,
                Math.min(getWidth() * .36f, getHeight() * .46f));
    }
    private int hit(float x) {
        float world = (x - getWidth() * .5f) * (rtl ? -1 : 1) /
                ShelfRenderer.bookWidth(getWidth(), getHeight());
        int nearest = Math.round(cursor);
        float best = Float.MAX_VALUE;
        for (int i = nearest - 8; i <= Math.round(cursor) + 8; i++) {
            float distance = Math.abs(world - ShelfPose.center(i, cursor));
            if (distance < best) { best = distance; nearest = i; }
        }
        return nearest;
    }

    @Override public boolean performClick() {
        super.performClick();
        listener.open(active);
        return true;
    }
    @Override public boolean onTouchEvent(MotionEvent event) {
        if (titles.length == 0) return false;
        float x = event.getX();
        int action = event.getActionMasked();
        if (action == MotionEvent.ACTION_DOWN) {
            cancelGlide();
            recycleTracker();
            tracker = VelocityTracker.obtain();
            tracker.addMovement(event);
            getParent().requestDisallowInterceptTouchEvent(true);
            downX = x;
            start = cursor;
            dragged = false;
            return true;
        }
        if (tracker == null) return false;
        tracker.addMovement(event);
        if (action == MotionEvent.ACTION_CANCEL || action == MotionEvent.ACTION_POINTER_DOWN) {
            glideTo(Math.round(cursor));
            recycleTracker();
            return true;
        }
        if (action != MotionEvent.ACTION_MOVE && action != MotionEvent.ACTION_UP) return true;
        float delta = (downX - x) * (rtl ? -1 : 1);
        dragged |= Math.abs(delta) >= slop;
        // ACTION_UP carries the final position even when motion samples were coalesced.
        if (dragged) update(start + delta / pitch());
        if (action == MotionEvent.ACTION_UP) {
            if (dragged) {
                tracker.computeCurrentVelocity(1000);
                float velocity = tracker.getXVelocity() * (rtl ? 1 : -1) / pitch();
                glideTo(ShelfPose.settle(start, cursor, velocity));
            } else {
                int target = hit(x);
                if (target != Math.round(cursor)) glideTo(target);
                else if (Math.abs(event.getY() - getHeight() * .5f) < getHeight() * .41f) performClick();
            }
            recycleTracker();
        }
        return true;
    }
    private void recycleTracker() {
        if (tracker != null) tracker.recycle();
        tracker = null;
    }
}
