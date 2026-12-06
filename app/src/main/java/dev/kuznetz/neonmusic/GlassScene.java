package dev.kuznetz.neonmusic;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.SweepGradient;
import android.graphics.Typeface;
import java.util.Arrays;

final class GlassScene {
    static final String[] STYLES = {"Вихрь", "Мембрана", "Туннель", "Каустика", "Рой"};
    private static final String[] CHOICES = {"Вихрь  ›", "Мембрана  ›", "Туннель  ›", "Каустика  ›", "Рой  ›"};
    private static final int BINS = 24;
    private static final int STEPS = 120;
    private static final float TURN = 6.2831853f;
    private static final float[] COS = new float[STEPS + 1];
    private static final float[] SIN = new float[STEPS + 1];
    private static final int LIME = 0xffdfff55;
    private static final int INK = 0xff101019;
    private static final int LABEL = 0xffa6a0b4;
    private static final int[] INK_LIGHT = {0xff322a18, 0xff2e1a36, 0xff1d2739, 0xff342127, 0xff182936};
    private static final int[] HIGHLIGHT = {LIME, 0xffff7fd6, 0xffbca3ff, 0xffffa561, 0xff70ffcb};

    static {
        for (int i = 0; i <= STEPS; i++) {
            COS[i] = (float) Math.cos(TURN * i / STEPS);
            SIN[i] = (float) Math.sin(TURN * i / STEPS);
        }
    }

    private final Path contour = new Path();
    private final Paint brush = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF bounds = new RectF();
    private final float[] bands = new float[BINS];
    private final float[] peaks = new float[BINS];
    private final Shader[] ambient = new Shader[STYLES.length];
    private final Shader[] inks = {
        new SweepGradient(0, 0, new int[]{LIME, 0xff77ffba, 0xff7656ed, 0xffff69cb, LIME}, null),
        new SweepGradient(0, 0, new int[]{0xffffaedf, 0xffbd57fe, 0xff64e8ff, 0xff9df3b5, 0xffffaedf}, null),
        new LinearGradient(-.72f, -.65f, .74f, .68f, new int[]{0xff6ebcfc, 0xffb291ff, 0xffff86d6, LIME}, null, Shader.TileMode.CLAMP),
        new LinearGradient(-.9f, .5f, .7f, -.6f, new int[]{0xfff83f8e, 0xffffa465, 0xfffff181, 0xffa782ff}, null, Shader.TileMode.CLAMP),
        new SweepGradient(0, 0, new int[]{0xff70ffcb, 0xfff3f777, 0xffff799f, 0xff578fff, 0xff70ffcb}, null)
    };
    private final Shader film = new RadialGradient(-.38f, -.48f, 1.54f,
        new int[]{0x98f9ffc9, 0x471ee9a7, 0x2a681ecd, 0x88ff3de0},
        new float[]{0, .36f, .7f, 1}, Shader.TileMode.CLAMP);
    private float width;
    private float height;
    private float unit;
    private float roll;
    private float travel;
    private float breath;
    private float bass, mid, high, pulse;
    private boolean motion;
    private float intensity = 1f;
    private float ringPhase = 1f;

    void setIntensity(int level) {
        intensity = level == 0 ? .57f : level == 2 ? 1.38f : 1f;
    }
    private int bpm;
    private String tempo = "";

    void resize(int width, int height, float density) {
        this.width = width;
        this.height = height;
        if (width <= 0 || height <= 0) return;
        unit = Math.min(density * 1.28f, Math.min(width / 280f, height / 202f));
        bounds.set(0, 0, width, height);
        for (int i = 0; i < ambient.length; i++) {
            ambient[i] = new RadialGradient(width * .47f, height * .47f, Math.max(width * .43f, height * .63f),
                new int[]{INK_LIGHT[i], INK, 0xff0c0d14}, new float[]{0, .71f, 1}, Shader.TileMode.CLAMP);
        }
    }

    void reset() {
        Arrays.fill(bands, 0);
        Arrays.fill(peaks, 0);
        pulse = bass = mid = high = roll = travel = breath = 0;
        motion = false;
        ringPhase = 1f;
        bpm = 0;
        tempo = "";
    }

    void advance(SpectrumReader.Frame frame, float seconds, boolean animate) {
        motion = animate;
        float attack = Math.min(1, seconds * 29);
        float release = Math.min(.9f, seconds * 8.5f);
        for (int i = 0; i < BINS; i++) {
            float input = frame == null ? 0f : clamp(frame.bands[i]);
            bands[i] += (input - bands[i]) * (input > bands[i] ? attack : release);
            peaks[i] = Math.max(bands[i], peaks[i] - seconds * .72f);
        }
        int estimate = frame == null ? 0 : frame.bpm;
        if (estimate != bpm) {
            bpm = estimate;
            tempo = bpm > 0 ? "≈ " + bpm + " BPM" : "";
        }
        if (!motion) {
            pulse = bass = mid = high = 0;
            return;
        }
        bass = group(0, 7);
        mid = group(7, 17);
        high = group(17, 24);
        float beat = frame == null ? 0f : clamp(frame.beat);
        if (beat > .43f && beat - pulse > .17f && ringPhase > .46f) ringPhase = 0;
        ringPhase = Math.min(1f, ringPhase + seconds * 1.9f);
        pulse += (beat - pulse) * (beat > pulse ? attack : release);
        if (frame != null) {
            float beatsPerSecond = bpm > 0 ? bpm / 60f : 1.05f;
            float speed = seconds * intensity;
            roll = (roll + speed * (beatsPerSecond * .34f + mid * .25f)) % 1f;
            travel = (travel + speed * (beatsPerSecond * .69f + bass * .32f)) % 1f;
            breath = (breath + speed * (beatsPerSecond * .27f + high * .22f)) % 1f;
        }
    }

    private float group(int from, int to) {
        float max = 0, total = 0;
        for (int i = from; i < to; i++) {
            max = Math.max(max, bands[i]);
            total += bands[i];
        }
        return .56f * max + .44f * total / (to - from);
    }

    void draw(Canvas canvas, int style, boolean hasFrame, boolean failed) {
        if (unit <= 0 || ambient[style] == null) return;
        use(ambient[style], Paint.Style.FILL, 0, 255);
        canvas.drawRoundRect(bounds, 20 * unit, 20 * unit, brush);
        float stageTop = 39 * unit;
        float stageBottom = height - 49 * unit;
        float radius = Math.min(width * .42f, (stageBottom - stageTop) * .49f);
        if (radius > 0) {
            canvas.save();
            canvas.clipRect(0, stageTop, width, stageBottom);
            canvas.translate(width * .5f, (stageTop + stageBottom) * .5f);
            canvas.scale(radius, radius);
            if (motion && ringPhase < 1f) {
                use(inks[style], Paint.Style.STROKE, .011f, (int) ((1f - ringPhase) * 60 * intensity));
                canvas.drawCircle(0, 0, .32f + .69f * ringPhase, brush);
            }
            float stretch = 1 + .075f * pulse * intensity;
            canvas.scale(stretch, stretch);
            switch (style) {
                case 0: vortex(canvas); break;
                case 1: membrane(canvas); break;
                case 2: tunnel(canvas); break;
                case 3: caustic(canvas); break;
                default: swarm(canvas); break;
            }
            canvas.restore();
        }
        String badge = failed ? "Спектр недоступен" : tempo;
        text(canvas, CHOICES[style], 15 * unit, 26 * unit, 13 * unit, 0xfff1edf9, false, Paint.Align.LEFT);
        text(canvas, badge, width - 15 * unit, 26 * unit, 10 * unit, LABEL, true, Paint.Align.RIGHT);
        spectrum(canvas, HIGHLIGHT[style], hasFrame);
    }

    private void vortex(Canvas canvas) {
        canvas.rotate(roll * 360f + 18f * sin(breath * TURN));
        for (int spiral = 0; spiral < 6; spiral++) {
            canvas.rotate(60);
            contour.reset();
            for (int i = 0; i <= STEPS; i++) {
                float t = i / (float) STEPS;
                float phi = t * (TURN * .92f) + breath * TURN;
                float w = .08f + .09f * band(i / 5) + .046f * pulse;
                float r = .062f + (.82f + .045f * bass) * t + w * sin(phi * 3);
                point(r * cos(phi), r * sin(phi), i == 0);
            }
            stroke(canvas, 0, .013f + .008f * high, 226);
        }
        use(film, Paint.Style.FILL, 0, 210);
        canvas.drawCircle(0, 0, .14f + .09f * pulse, brush);
        use(inks[0], Paint.Style.STROKE, .011f, 220);
        canvas.drawCircle(0, 0, .15f + .095f * pulse, brush);
    }

    private void membrane(Canvas canvas) {
        canvas.rotate(roll * 360f);
        for (int ring = 0; ring < 8; ring++) {
            contour.reset();
            for (int i = 0; i <= STEPS; i++) {
                float a = TURN * i / STEPS;
                float resonance = sin(a * 4 + roll * TURN + ring * .58f);
                float radial = .2f + ring * .079f + .071f * pulse
                    + (.052f + .164f * band(i / 5)) * resonance;
                point(COS[i] * radial, SIN[i] * radial * .91f, i == 0);
            }
            contour.close();
            if (ring == 7) {
                use(film, Paint.Style.FILL, 0, 126);
                canvas.drawPath(contour, brush);
            }
            stroke(canvas, 1, ring == 7 ? .016f : .008f, 135 + ring * 15);
        }
    }

    private void tunnel(Canvas canvas) {
        for (int layer = 0; layer < 12; layer++) {
            float depth = (layer + travel) / 12f;
            float spin = roll * TURN + depth * 2.35f;
            float size = .075f + depth * depth * (.86f + .057f * pulse);
            float x = .19f * sin(spin) * (1 - depth);
            float y = .13f * cos(spin) * (1 - depth);
            contour.reset();
            for (int i = 0; i <= STEPS; i += 2) {
                float a = i * TURN / STEPS;
                float ripple = 1 + (.095f + .08f * band(i / 5)) * cos(a * 6 + breath * TURN);
                point(x + size * ripple * cos(a + spin), y + size * ripple * sin(a + spin), i == 0);
            }
            contour.close();
            stroke(canvas, 2, .007f + .011f * depth, 82 + (int) (154 * depth));
        }
    }

    private void caustic(Canvas canvas) {
        canvas.rotate(12 + roll * 360f);
        for (int strand = 0; strand < 5; strand++) {
            float delay = strand * .11f;
            contour.reset();
            for (int i = 0; i <= STEPS; i++) {
                float a = TURN * i / STEPS;
                float intensity = 1 + .11f * pulse + .14f * band(i / 5);
                float x = intensity * (.54f * cos(a * 2) + .23f * sin(a * 5 + delay + breath * TURN));
                float y = intensity * (.47f * sin(a * 3 + delay) + .17f * cos(a * 4 - breath * TURN));
                point(x, y, i == 0);
            }
            contour.close();
            stroke(canvas, 3, .008f + .011f * high, 220 - strand * 26);
        }
    }

    private void swarm(Canvas canvas) {
        for (int i = 0; i < 128; i++) {
            float t = (i + 1) / 128f;
            float spread = .078f + .77f * (float) Math.sqrt(t);
            float band = band(i % BINS);
            float a = i * 2.399963f + roll * TURN + t * sin(breath * TURN) * 3;
            float r = spread + band * .13f + pulse * .055f;
            float x = r * cos(a);
            float y = r * sin(a);
            use(inks[4], Paint.Style.FILL, 0, 103 + (int) (142 * (.52f * band + .48f * (1 - t))));
            canvas.drawCircle(x, y, .009f + .015f * band + .007f * pulse * (1 - t), brush);
        }
    }

    private void spectrum(Canvas canvas, int color, boolean live) {
        float left = 15 * unit;
        float slot = (width - 30 * unit) / BINS;
        float base = height - 21 * unit;
        for (int i = 0; i < BINS; i++) {
            float x = left + i * slot;
            float bar = (1.5f + 23 * bands[i]) * unit;
            int alpha = live ? 80 + (int) (175 * bands[i]) : 42;
            fill((color & 0x00ffffff) | alpha << 24);
            canvas.drawRoundRect(x, base - bar, x + slot * .7f, base, unit, unit, brush);
            if (live && peaks[i] - bands[i] > .08f) {
                float peak = base - (2 + 23 * peaks[i]) * unit;
                fill(0x9eeae1fd);
                canvas.drawRect(x, peak, x + slot * .7f, peak + .65f * unit, brush);
            }
        }
        text(canvas, "36 Гц", left, height - 8 * unit, 8 * unit, LABEL, true, Paint.Align.LEFT);
        text(canvas, "16 кГц", width - 15 * unit, height - 8 * unit, 8 * unit, LABEL, true, Paint.Align.RIGHT);
    }

    private void stroke(Canvas canvas, int style, float width, int alpha) {
        use(inks[style], Paint.Style.STROKE, width + .035f, 20);
        canvas.drawPath(contour, brush);
        use(inks[style], Paint.Style.STROKE, width, alpha);
        canvas.drawPath(contour, brush);
    }

    private void use(Shader shader, Paint.Style style, float width, int alpha) {
        brush.setShader(shader);
        brush.setStyle(style);
        brush.setStrokeWidth(width);
        brush.setStrokeJoin(Paint.Join.ROUND);
        brush.setColor(Color.WHITE);
        brush.setAlpha(alpha);
    }

    private void fill(int color) {
        brush.setShader(null);
        brush.setStyle(Paint.Style.FILL);
        brush.setColor(color);
    }

    private void text(Canvas canvas, String text, float x, float y, float size, int color,
            boolean monospace, Paint.Align align) {
        fill(color);
        brush.setTypeface(monospace ? Typeface.MONOSPACE : Typeface.DEFAULT_BOLD);
        brush.setTextSize(size);
        brush.setTextAlign(align);
        canvas.drawText(text, x, y, brush);
    }

    private float band(int index) { return motion ? bands[index % BINS] : 0; }
    private static float clamp(float value) { return Math.min(1f, Math.max(0f, value)); }
    private static float sin(float phase) { return (float) Math.sin(phase); }
    private static float cos(float phase) { return (float) Math.cos(phase); }
    private void point(float x, float y, boolean first) {
        if (first) contour.moveTo(x, y);
        else contour.lineTo(x, y);
    }
}
