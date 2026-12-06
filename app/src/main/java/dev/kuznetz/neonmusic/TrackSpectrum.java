package dev.kuznetz.neonmusic;

import java.util.Arrays;

final class TrackSpectrum {
    static final int BANDS = 24;
    static final float HIGH_HZ = 16000.0f;
    static final float LOW_HZ = 36.0f;
    private static final int MASK = 4095;
    private final int hop;
    private final Listener listener;
    private final int sampleRate;
    private int write;
    private static final int SIZE = 4096;
    private static final float[] WINDOW = new float[SIZE];
    private static final float[] COS = new float[2048];
    private static final float[] SIN = new float[2048];
    private static final int[] REVERSED = new int[SIZE];
    private final float[] left = new float[SIZE];
    private final float[] right = new float[SIZE];
    private final float[] real = new float[SIZE];
    private final float[] imaginary = new float[SIZE];
    private final float[] bandPeak = new float[BANDS];
    private final float[] binPower = new float[2049];
    private final float[] bands = new float[BANDS];
    private final float[] previous = new float[BANDS];
    private final int[] bucket = new int[2048];
    private final BeatTracker beat = new BeatTracker();
    private int untilTransform = SIZE;

    interface Listener {
        void spectrum(long j, float[] fArr, int i, float f);
    }

    static {
        for (int i = 0; i < SIZE; i++) {
            WINDOW[i] = 0.5f - (((float) Math.cos((i * 6.283185307179586d) / 4096.0d)) * 0.5f);
            REVERSED[i] = Integer.reverse(i) >>> (32 - Integer.numberOfTrailingZeros(SIZE));
        }
        for (int i2 = 0; i2 < 2048; i2++) {
            double d = (i2 * (-6.283185307179586d)) / 4096.0d;
            COS[i2] = (float) Math.cos(d);
            SIN[i2] = (float) Math.sin(d);
        }
    }

    TrackSpectrum(int sampleRate, Listener listener) {
        this.sampleRate = sampleRate;
        this.listener = listener;
        hop = Math.max(128, sampleRate / 40);
        for (int bin = 1; bin < bucket.length; bin++) {
            bucket[bin] = bandFor((double) bin * sampleRate / SIZE);
        }
    }

    private int bandFor(double hz) {
        return (int) Math.floor(BANDS * Math.log(hz / LOW_HZ) / Math.log(HIGH_HZ / LOW_HZ));
    }

    void sample(float l, float r, long timeUs) {
        left[write] = l;
        right[write] = r;
        write = (write + 1) & MASK;
        if (--untilTransform != 0) return;
        untilTransform = hop;
        transform(Math.max(0, (timeUs - SIZE * 500000L / sampleRate) / 1000));
    }

    private void transform(long timeMs) {
        for (int i = 0; i < SIZE; i++) {
            int index = (write + i) & MASK;
            real[REVERSED[i]] = left[index] * WINDOW[i];
            imaginary[REVERSED[i]] = right[index] * WINDOW[i];
        }
        for (int width = 2; width <= SIZE; width *= 2) {
            int half = width / 2;
            int stride = SIZE / width;
            for (int start = 0; start < SIZE; start += width) {
                for (int j = 0; j < half; j++) {
                    int a = start + j;
                    int b = a + half;
                    int rotation = j * stride;
                    float r = real[b] * COS[rotation] - imaginary[b] * SIN[rotation];
                    float i = real[b] * SIN[rotation] + imaginary[b] * COS[rotation];
                    real[b] = real[a] - r;
                    imaginary[b] = imaginary[a] - i;
                    real[a] += r;
                    imaginary[a] += i;
                }
            }
        }
        Arrays.fill(bandPeak, 0);
        for (int bin = 1; bin < SIZE / 2; bin++) {
            int mirror = SIZE - bin;
            binPower[bin] = (real[bin] * real[bin] + imaginary[bin] * imaginary[bin]
                + real[mirror] * real[mirror] + imaginary[mirror] * imaginary[mirror]) * .25f;
        }
        for (int bin = 1; bin < SIZE / 2; bin++) {
            int band = bucket[bin];
            float power = binPower[bin];
            if (bin < 32) {
                if (power < binPower[bin - 1] || power <= binPower[bin + 1]) continue;
                double lower = Math.log(Math.max(1e-12, binPower[bin - 1]));
                double center = Math.log(Math.max(1e-12, power));
                double upper = Math.log(Math.max(1e-12, binPower[bin + 1]));
                double curvature = lower - 2 * center + upper;
                double location = curvature < -1e-9 ? bin + .5 * (lower - upper) / curvature : bin;
                band = bandFor(location * sampleRate / SIZE);
            }
            if (band >= 0 && band < BANDS) bandPeak[band] = Math.max(power, bandPeak[band]);
        }
        float lowRise = 0;
        float broadRise = 0;
        for (int band = 0; band < BANDS; band++) {
            float power = bandPeak[band] / ((SIZE / 4f) * (SIZE / 4f));
            float decibels = (float) (10 * Math.log10(Math.max(1e-8, power)));
            float level = clamp((decibels + 64) / 61);
            float rise = Math.max(0, level - previous[band]);
            if (band < 9) lowRise += rise;
            broadRise += rise;
            previous[band] = level;
            float response = level > bands[band] ? .83f : .28f;
            bands[band] += (level - bands[band]) * response;
        }
        beat.update(timeMs, .70f * lowRise / 9 + .30f * broadRise / BANDS);
        listener.spectrum(timeMs, bands, beat.bpm(timeMs), beat.pulse(timeMs));
    }

    static float clamp(float f) {
        return Math.max(0.0f, Math.min(1.0f, f));
    }

    static final class BeatTracker {
        private float average;
        private float lastFlux;
        private int period;
        private int size;
        private final long[] onsets = new long[9];
        private final int[] gaps = new int[8];
        private long lastBeat = -10000;

        BeatTracker() {
        }

        void update(long j, float f) {
            long j2 = this.lastBeat;
            if (j - j2 > 1400) {
                this.size = 0;
                this.period = 0;
            }
            if (j - j2 >= 240 && f > Math.max(0.028f, this.average * 2.45f) && f > this.lastFlux * 1.07f) {
                this.lastBeat = j;
                int i = this.size;
                long[] jArr = this.onsets;
                if (i == jArr.length) {
                    System.arraycopy(jArr, 1, jArr, 0, jArr.length - 1);
                    this.size--;
                }
                long[] jArr2 = this.onsets;
                int i2 = this.size;
                this.size = i2 + 1;
                jArr2[i2] = j;
                findPeriod();
            }
            float f2 = this.average;
            this.average = f2 + ((f - f2) * 0.055f);
            this.lastFlux = f;
        }

        private void findPeriod() {
            if (this.size < 4) {
                return;
            }
            int i = 0;
            int i2 = 0;
            for (int i3 = 1; i3 < this.size; i3++) {
                long[] jArr = this.onsets;
                int i4 = (int) (jArr[i3] - jArr[i3 - 1]);
                if (i4 >= 280 && i4 <= 1250) {
                    this.gaps[i2] = i4;
                    i2++;
                }
            }
            if (i2 < 3) {
                this.period = 0;
                return;
            }
            Arrays.sort(this.gaps, 0, i2);
            int i5 = this.gaps[i2 / 2];
            int i6 = 0;
            int i7 = 0;
            for (int i8 = 0; i8 < i2; i8++) {
                if (Math.abs(this.gaps[i8] - i5) <= i5 * 0.13f) {
                    i6++;
                    i7 += this.gaps[i8];
                }
            }
            if (i6 >= 3 && i6 * 3 >= i2 * 2) {
                i = i7 / i6;
            }
            this.period = i;
        }

        int bpm(long j) {
            int i = this.period;
            if (i <= 0 || j - this.lastBeat > i * 2) {
                return 0;
            }
            return Math.round(60000.0f / i);
        }

        float pulse(long j) {
            long j2 = j - this.lastBeat;
            int i = this.period;
            if (i > 0 && j2 >= i && j2 < i * 2) {
                j2 -= i;
            }
            return (float) Math.exp((-j2) / (i > 0 ? Math.max(95.0f, i * 0.24f) : 130.0f));
        }
    }
}
