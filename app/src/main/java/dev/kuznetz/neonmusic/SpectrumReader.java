package dev.kuznetz.neonmusic;

import android.content.Context;
import android.media.AudioFormat;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.net.Uri;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

final class SpectrumReader {
    private static final int CAPACITY = 384;
    private static final int LOOK_AHEAD_MS = 2600;
    private final Context context;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private Future<?> job;
    private Capture active;

    SpectrumReader(Context context) { this.context = context.getApplicationContext(); }

    static final class Frame {
        final float[] bands = new float[24];
        int bpm;
        float beat;
    }

    void start(Uri uri, int position) {
        stop();
        Capture capture = new Capture(position);
        active = capture;
        job = worker.submit(() -> decode(uri, capture));
    }

    boolean frame(int position, Frame output) {
        Capture capture = active;
        if (capture == null) return false;
        capture.position = position;
        return capture.read(position, output);
    }

    boolean failed() { return active != null && active.failed; }

    void stop() {
        if (job != null) job.cancel(true);
        job = null;
        active = null;
    }

    void close() {
        stop();
        worker.shutdownNow();
    }

    private static final class Capture {
        final long[] time = new long[CAPACITY];
        final Frame[] frames = new Frame[CAPACITY];
        final int startPosition;
        volatile int position;
        volatile boolean failed;
        int next;
        int count;

        Capture(int position) { this.position = startPosition = position; }

        synchronized void add(long timestamp, float[] levels, int bpm, float beat) {
            Frame frame = frames[next];
            if (frame == null) frames[next] = frame = new Frame();
            time[next] = timestamp;
            System.arraycopy(levels, 0, frame.bands, 0, levels.length);
            frame.bpm = bpm;
            frame.beat = beat;
            next = (next + 1) % CAPACITY;
            count = Math.min(CAPACITY, count + 1);
        }

        synchronized boolean read(int position, Frame output) {
            if (count == 0) return false;
            int first = (next - count + CAPACITY) % CAPACITY;
            int last = (next + CAPACITY - 1) % CAPACITY;
            if (position < time[first] - 95 || position > time[last] + 100) return false;
            int low = 0;
            int high = count - 1;
            while (low < high) {
                int middle = (low + high + 1) / 2;
                if (time[(first + middle) % CAPACITY] <= position) low = middle;
                else high = middle - 1;
            }
            int a = (first + low) % CAPACITY;
            Frame before = frames[a];
            int b = (first + Math.min(low + 1, count - 1)) % CAPACITY;
            Frame after = frames[b];
            float mix = a == b || time[a] == time[b] ? 0
                : TrackSpectrum.clamp((float) (position - time[a]) / (time[b] - time[a]));
            for (int band = 0; band < output.bands.length; band++) {
                output.bands[band] = before.bands[band] + (after.bands[band] - before.bands[band]) * mix;
            }
            output.bpm = before.bpm;
            output.beat = before.beat + (after.beat - before.beat) * mix;
            return true;
        }
    }

    private void decode(Uri uri, Capture capture) {
        MediaExtractor extractor = new MediaExtractor();
        MediaCodec codec = null;
        try {
            extractor.setDataSource(context, uri, null);
            MediaFormat source = selectAudio(extractor);
            String mime = source.getString(MediaFormat.KEY_MIME);
            long originUs = Math.max(0, extractor.getSampleTime());
            long startUs = Math.max(0, capture.startPosition - 5000) * 1000L;
            if (startUs > 0) extractor.seekTo(startUs + originUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC);
            if ("audio/raw".equals(mime)) {
                readRaw(extractor, source, capture, originUs);
                return;
            }

            codec = MediaCodec.createDecoderByType(mime);
            codec.configure(source, null, null, 0);
            codec.start();
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            PcmInput pcm = null;
            boolean inputEnded = false;
            int inactivePolls = 0;
            while (!Thread.currentThread().isInterrupted()) {
                boolean progressed = false;
                if (!inputEnded) {
                    int input = codec.dequeueInputBuffer(0);
                    if (input >= 0) {
                        ByteBuffer buffer = codec.getInputBuffer(input);
                        if (buffer == null) throw new IOException("Missing decoder input buffer");
                        buffer.clear();
                        int bytes = extractor.readSampleData(buffer, 0);
                        inputEnded = bytes < 0;
                        if (inputEnded) codec.queueInputBuffer(input, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                        else {
                            codec.queueInputBuffer(input, 0, bytes, extractor.getSampleTime(), 0);
                            extractor.advance();
                        }
                        progressed = true;
                    }
                }
                int output = codec.dequeueOutputBuffer(info, 4000);
                if (output == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    pcm = new PcmInput(codec.getOutputFormat(), capture);
                    progressed = true;
                } else if (output >= 0) {
                    try {
                        ByteBuffer buffer = codec.getOutputBuffer(output);
                        if (buffer != null && info.size > 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                            if (pcm == null) pcm = new PcmInput(codec.getOutputFormat(output), capture);
                            long timeUs = Math.max(0, info.presentationTimeUs - originUs);
                            awaitPlayback(capture, timeUs);
                            buffer.position(info.offset);
                            buffer.limit(info.offset + info.size);
                            pcm.read(buffer, timeUs);
                        }
                    } finally {
                        codec.releaseOutputBuffer(output, false);
                    }
                    if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
                    progressed = true;
                }
                inactivePolls = progressed ? 0 : inactivePolls + 1;
                if (inactivePolls > 750) throw new IOException("Audio decoder stalled");
            }
        } catch (InterruptedException stopped) {
            Thread.currentThread().interrupt();
        } catch (IOException | RuntimeException error) {
            capture.failed = true;
        } finally {
            if (codec != null) codec.release();
            extractor.release();
        }
    }

    private MediaFormat selectAudio(MediaExtractor extractor) throws IOException {
        for (int i = 0; i < extractor.getTrackCount(); i++) {
            MediaFormat format = extractor.getTrackFormat(i);
            String mime = format.getString(MediaFormat.KEY_MIME);
            if (mime != null && mime.startsWith("audio/")) {
                extractor.selectTrack(i);
                return format;
            }
        }
        throw new IOException("Missing audio track");
    }

    private void readRaw(MediaExtractor extractor, MediaFormat format, Capture capture, long originUs)
            throws IOException, InterruptedException {
        PcmInput pcm = new PcmInput(format, capture);
        int size = format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE) ? format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) : 0;
        ByteBuffer buffer = ByteBuffer.allocate(Math.max(65536, Math.min(1048576, size)));
        while (!Thread.currentThread().isInterrupted()) {
            buffer.clear();
            int bytes = extractor.readSampleData(buffer, 0);
            if (bytes < 0) return;
            if (bytes > buffer.capacity()) throw new IOException("PCM packet exceeds buffer");
            long timeUs = Math.max(0, extractor.getSampleTime() - originUs);
            awaitPlayback(capture, timeUs);
            buffer.position(0);
            buffer.limit(bytes);
            pcm.read(buffer, timeUs);
            if (!extractor.advance()) return;
        }
    }

    private void awaitPlayback(Capture capture, long timeUs) throws InterruptedException {
        while (timeUs / 1000 > capture.position + LOOK_AHEAD_MS) Thread.sleep(45);
        if (Thread.currentThread().isInterrupted()) throw new InterruptedException();
    }

    private static final class PcmInput {
        private final TrackSpectrum spectrum;
        private final int rate;
        private final int channels;
        private final int encoding;
        private final int sampleBytes;

        PcmInput(MediaFormat format, Capture capture) throws IOException {
            rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE);
            channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
            encoding = format.containsKey("pcm-encoding") ? format.getInteger("pcm-encoding") : AudioFormat.ENCODING_PCM_16BIT;
            switch (encoding) {
                case AudioFormat.ENCODING_PCM_8BIT: sampleBytes = 1; break;
                case AudioFormat.ENCODING_PCM_16BIT: sampleBytes = 2; break;
                case AudioFormat.ENCODING_PCM_24BIT_PACKED: sampleBytes = 3; break;
                case AudioFormat.ENCODING_PCM_FLOAT:
                case AudioFormat.ENCODING_PCM_32BIT: sampleBytes = 4; break;
                default: throw new IOException("Unsupported PCM encoding");
            }
            if (rate <= 0 || channels <= 0 || channels > 32) throw new IOException("Invalid PCM format");
            spectrum = new TrackSpectrum(rate, capture::add);
        }

        void read(ByteBuffer input, long timeUs) {
            input.order(ByteOrder.nativeOrder());
            int frame = channels * sampleBytes;
            int samples = input.remaining() / frame;
            for (int i = 0; i < samples; i++) {
                int offset = input.position();
                float left = sample(input);
                float right = channels > 1 ? sample(input) : left;
                input.position(offset + frame);
                spectrum.sample(left, right, timeUs + i * 1000000L / rate);
            }
        }

        private float sample(ByteBuffer input) {
            switch (encoding) {
                case AudioFormat.ENCODING_PCM_8BIT: return ((input.get() & 255) - 128) / 128f;
                case AudioFormat.ENCODING_PCM_16BIT: return input.getShort() / 32768f;
                case AudioFormat.ENCODING_PCM_24BIT_PACKED:
                    return ((input.get() & 255) | ((input.get() & 255) << 8) | (input.get() << 16)) / 8388608f;
                case AudioFormat.ENCODING_PCM_32BIT: return input.getInt() / 2147483648f;
                default:
                    float value = input.getFloat();
                    return Float.isNaN(value) ? 0f : Math.max(-1f, Math.min(1f, value));
            }
        }
    }
}
