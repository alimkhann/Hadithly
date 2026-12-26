package com.hadithly.app.features.library;

import static android.opengl.EGL14.*;
import static android.opengl.GLES20.*;

import android.content.res.Resources;
import android.graphics.Bitmap;
import android.graphics.SurfaceTexture;
import android.graphics.Typeface;
import android.opengl.EGLConfig;
import android.opengl.EGLContext;
import android.opengl.EGLDisplay;
import android.opengl.EGLSurface;
import android.opengl.GLUtils;
import android.os.Handler;
import android.os.HandlerThread;
import android.util.Log;
import android.util.LruCache;

import java.util.concurrent.atomic.AtomicBoolean;

final class ShelfRenderer {
    private static final String VERTEX =
            "attribute vec3 position, normal; attribute vec2 uv;\n" +
            "uniform vec4 pose; uniform vec2 extent;\n" +
            "varying vec2 tex; varying vec3 n;\n" +
            "void main() {\n" +
            "  float s = pose.z, c = pose.w;\n" +
            "  mat3 yaw = mat3(c,0.,-s, 0.,1.,0., s,0.,c);\n" +
            "  vec3 p = yaw * position;\n" +
            "  float focal = 1. - p.z / " + ShelfPose.FOCAL + ";\n" +
            "  vec2 face = vec2(p.x, .9982 * p.y - .060 * p.z);\n" +
            "  gl_Position = vec4((face + pose.xy * focal) * extent, -p.z, focal);\n" +
            "  n = yaw * normal; tex = uv;\n" +
            "}";
    private static final String FRAGMENT =
            "precision mediump float; varying vec2 tex; varying vec3 n; uniform sampler2D jacket;\n" +
            "void main() {\n" +
            "  vec3 N = normalize(n); vec3 L = normalize(vec3(-.43,.68,.76));\n" +
            "  float diffuse = max(0.,dot(N,L));\n" +
            "  float glint = pow(max(0.,dot(N,normalize(vec3(-.38,.10,1.)))),42.);\n" +
            "  vec3 fabric = texture2D(jacket,tex).rgb;\n" +
            "  float shade = .78 + .32 * diffuse - .12 * smoothstep(.65,1.,tex.y);\n" +
            "  gl_FragColor = vec4(fabric * shade + vec3(.105,.100,.089) * glint,1.);\n" +
            "}";

    private final HandlerThread thread = new HandlerThread("Hadithly.Shelf");
    private final Handler worker;
    private final AtomicBoolean requested = new AtomicBoolean();
    private final Resources resources;
    private final SurfaceTexture target;
    private final Runnable fallback;
    private BookMesh mesh;
    private final LruCache<Integer, Integer> textures = new LruCache<Integer, Integer>(18) {
        @Override protected void entryRemoved(boolean evicted, Integer key, Integer id, Integer next) {
            glDeleteTextures(1, new int[]{id}, 0);
        }
    };
    private volatile boolean closed;
    private volatile boolean visible = true;
    private volatile float cursor;
    private volatile boolean rtl;
    private volatile int width, height;
    private String[] titles = {};
    private int[] covers = {};
    private String[] authoredTextures = {};
    private int[] clothColors = {};
    private Typeface spineTypeface = Typeface.DEFAULT;
    private EGLDisplay display = EGL_NO_DISPLAY;
    private EGLContext context = EGL_NO_CONTEXT;
    private EGLSurface surface = EGL_NO_SURFACE;
    private int position, normal, uv, pose, extent;

    ShelfRenderer(Resources resources, SurfaceTexture target, Runnable fallback) {
        this.resources = resources;
        this.target = target;
        this.fallback = fallback;
        thread.start();
        worker = new Handler(thread.getLooper());
        worker.post(() -> {
            if (closed) return;
            try {
                mesh = new BookMesh();
                connect();
            }
            catch (RuntimeException e) { fail(e); }
        });
    }

    void catalog(String[] titles, int[] covers, String[] authoredTextures, int[] clothColors, Typeface spineTypeface,
                 float position, boolean isRtl) {
        cursor = position;
        rtl = isRtl;
        worker.post(() -> {
            if (closed) return;
            textures.evictAll();
            this.titles = titles;
            this.covers = covers;
            this.authoredTextures = authoredTextures;
            this.clothColors = clothColors;
            this.spineTypeface = spineTypeface;
            request();
        });
    }

    void resize(int w, int h) {
        width = w;
        height = h;
        request();
    }

    void seek(float position, boolean isRtl) {
        cursor = position;
        rtl = isRtl;
        request();
    }

    void setVisible(boolean visible) {
        this.visible = visible;
        if (visible) request();
    }

    private void request() {
        if (closed || !visible || !requested.compareAndSet(false, true)) return;
        worker.post(() -> {
            requested.set(false);
            if (closed || !visible || titles.length == 0 || width == 0 || height == 0) return;
            try { draw(width, height, cursor, rtl); }
            catch (RuntimeException e) { fail(e); }
        });
    }

    private void fail(RuntimeException error) {
        Log.w("Hadithly.Shelf", "3D shelf unavailable; returning to covers", error);
        closed = true;
        fallback.run();
    }

    // TextureView returns false in onSurfaceTextureDestroyed: release only after the final GLES frame.
    void release() {
        closed = true;
        worker.post(() -> {
            if (display != EGL_NO_DISPLAY) {
                textures.evictAll();
                eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
                if (surface != EGL_NO_SURFACE) eglDestroySurface(display, surface);
                if (context != EGL_NO_CONTEXT) eglDestroyContext(display, context);
                eglTerminate(display);
                eglReleaseThread();
            }
            target.release();
            thread.quitSafely();
        });
    }

    private void connect() {
        display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
        int[] version = new int[2];
        require(eglInitialize(display, version, 0, version, 1), "EGL initialization");
        int[] attrs = {EGL_RED_SIZE,8, EGL_GREEN_SIZE,8, EGL_BLUE_SIZE,8, EGL_ALPHA_SIZE,8,
                EGL_DEPTH_SIZE,16, EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,
                EGL_SURFACE_TYPE,EGL_WINDOW_BIT, EGL_NONE};
        EGLConfig[] configs = new EGLConfig[1];
        int[] count = new int[1];
        require(eglChooseConfig(display, attrs, 0, configs, 0, 1, count, 0) && count[0] > 0, "EGL config");
        context = eglCreateContext(display, configs[0], EGL_NO_CONTEXT,
                new int[] {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE}, 0);
        surface = eglCreateWindowSurface(display, configs[0], target, new int[]{EGL_NONE}, 0);
        require(context != EGL_NO_CONTEXT && surface != EGL_NO_SURFACE &&
                eglMakeCurrent(display, surface, surface, context), "EGL surface");
        int program = glCreateProgram();
        attach(program, GL_VERTEX_SHADER, VERTEX);
        attach(program, GL_FRAGMENT_SHADER, FRAGMENT);
        glLinkProgram(program);
        glGetProgramiv(program, GL_LINK_STATUS, count, 0);
        if (count[0] != GL_TRUE) throw new IllegalStateException(glGetProgramInfoLog(program));
        glUseProgram(program);
        glUniform1i(glGetUniformLocation(program, "jacket"), 0);
        pose = glGetUniformLocation(program, "pose");
        extent = glGetUniformLocation(program, "extent");
        int[] buffers = new int[2];
        glGenBuffers(2, buffers, 0);
        glBindBuffer(GL_ARRAY_BUFFER, buffers[0]);
        glBufferData(GL_ARRAY_BUFFER, mesh.vertices.remaining() * Float.BYTES, mesh.vertices, GL_STATIC_DRAW);
        glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, buffers[1]);
        glBufferData(GL_ELEMENT_ARRAY_BUFFER, mesh.indices.remaining() * Short.BYTES, mesh.indices, GL_STATIC_DRAW);
        position = attribute(program, "position", 3, 0);
        normal = attribute(program, "normal", 3, 3);
        uv = attribute(program, "uv", 2, 6);
        glEnable(GL_DEPTH_TEST);
        glClearColor(0f,0f,0f,0f);
    }

    private static int attribute(int program, String name, int size, int offset) {
        int index = glGetAttribLocation(program, name);
        glEnableVertexAttribArray(index);
        glVertexAttribPointer(index, size, GL_FLOAT, false, BookMesh.STRIDE, offset * Float.BYTES);
        return index;
    }
    private static void require(boolean ok, String operation) {
        if (!ok) throw new IllegalStateException(operation + ": " + eglGetError());
    }
    private static void attach(int program, int type, String source) {
        int shader = glCreateShader(type);
        glShaderSource(shader, source);
        glCompileShader(shader);
        int[] status = new int[1];
        glGetShaderiv(shader, GL_COMPILE_STATUS, status, 0);
        if (status[0] != GL_TRUE) throw new IllegalStateException(glGetShaderInfoLog(shader));
        glAttachShader(program, shader);
        glDeleteShader(shader);
    }

    private int texture(int index) {
        Integer known = textures.get(index);
        if (known != null) return known;
        Bitmap atlas = BookTexture.create(resources, covers[index], authoredTextures[index], clothColors[index], titles[index], index, spineTypeface);
        int[] handle = new int[1];
        glGenTextures(1, handle, 0);
        glBindTexture(GL_TEXTURE_2D, handle[0]);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        GLUtils.texImage2D(GL_TEXTURE_2D, 0, atlas, 0);
        atlas.recycle();
        textures.put(index, handle[0]);
        return handle[0];
    }

    static float bookWidth(int width, int height) {
        return Math.min(width * .52f, height * .49f);
    }

    private void draw(int width, int height, float cursor, boolean rtl) {
        glViewport(0, 0, width, height);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
        float size = bookWidth(width, height);
        int center = Math.round(cursor);
        float half = width / (2f * size);
        int limit = Math.min(8, (int) Math.ceil(half / .26f) + 1);
        for (int i = center - limit; i <= center + limit && !closed && visible; i++) {
            float offset = ShelfPose.center(i, cursor);
            float distance = i - cursor;
            if (Math.abs(offset) > half + ShelfPose.span(distance) * .5f) continue;
            int index = ShelfPose.wrap(i, titles.length);
            float angle = ShelfPose.angle(distance);
            float focus = Math.max(0f, (float) Math.cos(angle));
            float scale = 1f - .092f * (1f - focus);
            float x = offset * (rtl ? -1 : 1) / scale - ShelfPose.midpoint(distance);
            glBindTexture(GL_TEXTURE_2D, texture(index));
            glUniform2f(extent, 2f * size * scale / width, 2f * size * scale / height);
            glUniform4f(pose, x, focus * .026f, (float) Math.sin(angle), (float) Math.cos(angle));
            glDrawElements(GL_TRIANGLES, mesh.indices.limit(), GL_UNSIGNED_SHORT, 0);
        }
        if (!closed && visible) require(eglSwapBuffers(display, surface), "EGL swap");
    }
}
