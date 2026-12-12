package com.hadithly.app.features.library;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.nio.ShortBuffer;

final class BookMesh {
    static final int STRIDE = 8 * Float.BYTES;
    static final int WIDTH = 512;
    static final int HEIGHT = 576;
    static final int JACKET = 384;
    static final int SPINE = 96;
    private static final int SEGMENTS = 16;
    private static final float Z = ShelfPose.DEPTH * .5f;
    private static final float H = .75f;
    private static final float SEAM = -.459f;
    private static final float[] PRINT = {1, 1, JACKET - 1, HEIGHT - 1};
    private static final float[] LINEN = {485, 1, 508, 286};
    private static final float[] PAPER = {485, 290, 508, 574};
    final FloatBuffer vertices = ByteBuffer.allocateDirect(256 * STRIDE).order(ByteOrder.nativeOrder()).asFloatBuffer();
    final ShortBuffer indices = ByteBuffer.allocateDirect(384 * Short.BYTES).order(ByteOrder.nativeOrder()).asShortBuffer();

    BookMesh() {
        board(SEAM, .5f, H, Z - .014f, Z, PRINT, LINEN);
        board(SEAM, .5f, H, -Z, -Z + .014f, LINEN, LINEN);
        board(SEAM, .483f, H - .015f, -Z + .014f, Z - .014f, PAPER, PAPER);
        for (int i = 0; i < SEGMENTS; i++) {
            double a = i * Math.PI / SEGMENTS, b = (i + 1) * Math.PI / SEGMENTS;
            float x1 = SEAM - .041f * (float) Math.sin(a), z1 = Z * (float) Math.cos(a);
            float x2 = SEAM - .041f * (float) Math.sin(b), z2 = Z * (float) Math.cos(b);
            float u1 = JACKET + SPINE - 1 - (SPINE - 2f) * i / SEGMENTS;
            float u2 = JACKET + SPINE - 1 - (SPINE - 2f) * (i + 1) / SEGMENTS;
            int start = vertices.position() / 8;
            spineVertex(x1, H, z1, a, u1, 1);
            spineVertex(x1, -H, z1, a, u1, HEIGHT - 1);
            spineVertex(x2, -H, z2, b, u2, HEIGHT - 1);
            spineVertex(x2, H, z2, b, u2, 1);
            quad(start);
            for (int sign : new int[] {-1, 1}) {
                int cap = vertices.position() / 8;
                vertex(SEAM, sign * H, 0, 0, sign, 0, 492, 100);
                vertex(x1, sign * H, z1, 0, sign, 0, 492, 100);
                vertex(x2, sign * H, z2, 0, sign, 0, 492, 100);
                triangle(cap, cap + 1, cap + 2);
            }
        }
        vertices.flip();
        indices.flip();
    }

    private void board(float l, float r, float h, float back, float front, float[] face, float[] rim) {
        rect(0, 0, 1, face, l,h,front, r,h,front, r,-h,front, l,-h,front);
        rect(0, 0, -1, rim, r,h,back, l,h,back, l,-h,back, r,-h,back);
        rect(1, 0, 0, rim, r,h,front, r,h,back, r,-h,back, r,-h,front);
        rect(-1, 0, 0, rim, l,h,back, l,h,front, l,-h,front, l,-h,back);
        rect(0, 1, 0, rim, l,h,front, l,h,back, r,h,back, r,h,front);
        rect(0, -1, 0, rim, l,-h,back, l,-h,front, r,-h,front, r,-h,back);
    }

    private void rect(float nx, float ny, float nz, float[] uv, float... xyz) {
        int start = vertices.position() / 8;
        for (int i = 0; i < 4; i++) {
            vertex(xyz[i*3], xyz[i*3+1], xyz[i*3+2], nx, ny, nz,
                    uv[i == 0 || i == 3 ? 0 : 2], uv[i < 2 ? 1 : 3]);
        }
        quad(start);
    }

    private void spineVertex(float x, float y, float z, double a, float u, float v) {
        double nx = -Math.sin(a) * Z, nz = Math.cos(a) * .041;
        double length = Math.hypot(nx, nz);
        vertex(x, y, z, (float) (nx / length), 0, (float) (nz / length), u, v);
    }

    private void vertex(float x, float y, float z, float nx, float ny, float nz, float u, float v) {
        vertices.put(x).put(y).put(z).put(nx).put(ny).put(nz).put(u / WIDTH).put(v / HEIGHT);
    }
    private void quad(int a) { triangle(a, a+1, a+2); triangle(a, a+2, a+3); }
    private void triangle(int a, int b, int c) { indices.put((short) a).put((short) b).put((short) c); }
}
