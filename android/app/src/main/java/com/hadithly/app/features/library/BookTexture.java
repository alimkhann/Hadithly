package com.hadithly.app.features.library;

import android.content.res.Resources;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.Shader;
import android.graphics.Typeface;
import java.io.IOException;
import java.io.InputStream;

final class BookTexture {
    private static final int[] CLOTH = {
        0xff29292a, 0xffb9b9b6, 0xff1b3059, 0xff611821, 0xff1b3a29, 0xff492a39, 0xff533425
    };

    static Bitmap create(Resources resources, int cover, String title, int index, Typeface spineTypeface) {
        return create(resources, cover, null, index < CLOTH.length ? CLOTH[index] : 0xff39332e,
                title, index, spineTypeface);
    }

    static Bitmap create(Resources resources, int cover, String authoredTexture, int cloth,
                         String title, int index, Typeface spineTypeface) {
        int base = cloth != 0 ? cloth : 0xff39332e;
        int ink = (Color.red(base) * 299 + Color.green(base) * 587 + Color.blue(base) * 114) / 1000 > 145
                ? 0xff242321 : 0xfff5ede2;
        Bitmap atlas = Bitmap.createBitmap(BookMesh.WIDTH, BookMesh.HEIGHT, Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(atlas);
        canvas.drawColor(base);
        Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        paint.setTypeface(spineTypeface);
        boolean printed = false;
        if (authoredTexture != null) {
            try (InputStream stream = resources.getAssets().open(authoredTexture)) {
                Bitmap raw = BitmapFactory.decodeStream(stream);
                if (raw != null) {
                    canvas.drawBitmap(raw, new Rect(0, 0, raw.getWidth(), raw.getHeight()),
                            new Rect(0, 0, BookMesh.JACKET, BookMesh.HEIGHT), paint);
                    raw.recycle();
                    printed = true;
                }
            } catch (IOException ignored) { /* Missing optional artwork uses the neutral bound volume. */ }
        }
        if (!printed && cover != 0) {
            Bitmap raw = BitmapFactory.decodeResource(resources, cover);
            // The shared PNG includes transparent margin and a bookmark under the jacket.
            if (raw != null) {
                Rect crop = new Rect(31, 19, 688, 1007);
                canvas.drawBitmap(raw, crop, new Rect(0, 0, BookMesh.JACKET, BookMesh.HEIGHT), paint);
                paint.setAlpha(85);
                canvas.drawBitmap(raw, new Rect(390, 303, 535, 1000), new Rect(384, 0, 480, 576), paint);
                raw.recycle();
                printed = true;
                paint.setAlpha(255);
            }
        }
        if (!printed) {
            paint.setColor(ink);
            paint.setTextSize(39f);
            for (int i = 0, top = 76; i < title.length() && top < 520; top += 50) {
                int count = paint.breakText(title, i, title.length(), true, 326, null);
                if (count == 0) break;
                canvas.drawText(title, i, i + count, 28, top, paint);
                i += count;
            }
        }
        // Hot-stamped title and two debossed binding rules, mapped across the curved spine.
        paint.setColor(ink);
        paint.setTextSize(33);
        paint.setTextScaleX(Math.min(1f, 440f / Math.max(1f, paint.measureText(title))));
        canvas.save();
        canvas.translate(421, 42);
        canvas.rotate(90f);
        canvas.drawText(title, 0, 0, paint);
        canvas.restore();
        paint.setShader(new LinearGradient(384f, 0, 480f, 0, new int[] {
            0x80000000, 0x18ffffff, 0x02000000, 0x57000000
        }, new float[] { 0f, .20f, .62f, 1f }, Shader.TileMode.CLAMP));
        canvas.drawRect(384, 0, 480, 576, paint);
        paint.setShader(null);
        paint.setColor(ink);
        paint.setAlpha(155);
        canvas.drawRect(384, 521, 480, 524, paint);
        canvas.drawRect(384, 530, 480, 531, paint);
        for (int i = 480; i < 512; i++) {
            int grey = 192 + (i * 23 % 47);
            paint.setColor(Color.rgb(grey, grey - 11, grey - 21));
            canvas.drawRect(i, 288, i + 1, 576, paint);
        }
        return atlas;
    }
}
