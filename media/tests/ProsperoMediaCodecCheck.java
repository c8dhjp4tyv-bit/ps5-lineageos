/* SPDX-License-Identifier: Apache-2.0 */
import android.graphics.ImageFormat;
import android.graphics.Rect;
import android.media.Image;
import android.media.ImageReader;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.os.Handler;
import android.os.HandlerThread;
import android.view.Surface;
import java.io.FileInputStream;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Clear-content MediaCodec checks for the Prospero AVC decoder.
 *
 * Usage: ProsperoMediaCodecCheck [--surface] [--seek N] [--inventory] [--allow-default] clip
 * Prints one "FRAME index pts WxH sha256" line per decoded frame, hashing the
 * visible Y plane followed by interleaved U/V rows.
 */
public final class ProsperoMediaCodecCheck {
    private static final String CODEC = "c2.prospero.avc.decoder";
    private static final long LIMIT_NS = 90_000_000_000L;

    private static final class Plane {
        final ByteBuffer bytes;
        final int start, row, step;

        Plane(Image.Plane p) {
            bytes = p.getBuffer().duplicate();
            start = bytes.position();
            row = p.getRowStride();
            step = p.getPixelStride();
            if (row <= 0 || step <= 0) throw new IllegalStateException("Invalid YUV plane stride");
        }

        int offset(int x, int y, int samples) {
            long from = (long) start + (long) y * row + (long) x * step;
            long last = from + (long) (samples - 1) * step;
            if (from < start || last >= bytes.limit()) throw new IllegalStateException("YUV row outside plane");
            return (int) from;
        }
    }

    private static String hashImage(Image image, int[] size) throws Exception {
        Rect crop = image.getCropRect();
        Image.Plane[] planes = image.getPlanes();
        int w = crop.width(), h = crop.height();
        if (w <= 0 || h <= 0 || (w & 1) != 0 || (h & 1) != 0 || crop.left < 0 || crop.top < 0 ||
                ((crop.left | crop.top) & 1) != 0 || planes.length != 3) {
            throw new IllegalStateException("Unexpected image crop or planes: " + crop);
        }
        size[0] = w;
        size[1] = h;
        Plane y = new Plane(planes[0]), u = new Plane(planes[1]), v = new Plane(planes[2]);
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        byte[] row = new byte[w];
        int chromaSamples = w / 2;
        byte[] uRow = new byte[(chromaSamples - 1) * u.step + 1];
        byte[] vRow = new byte[(chromaSamples - 1) * v.step + 1];
        for (int r = 0; r < h; ++r) {
            int pos = y.offset(crop.left, crop.top + r, w);
            if (y.step == 1) {
                y.bytes.position(pos);
                y.bytes.get(row, 0, w);
            } else {
                for (int i = 0; i < w; ++i) row[i] = y.bytes.get(pos + i * y.step);
            }
            digest.update(row);
        }
        for (int r = 0; r < h / 2; ++r) {
            int up = u.offset(crop.left / 2, crop.top / 2 + r, w / 2);
            int vp = v.offset(crop.left / 2, crop.top / 2 + r, w / 2);
            // Plane ByteBuffers can start at different addresses even if their
            // positions match; read each plane without assuming shared storage.
            u.bytes.position(up);
            u.bytes.get(uRow);
            v.bytes.position(vp);
            v.bytes.get(vRow);
            for (int i = 0; i < chromaSamples; ++i) {
                row[2 * i] = uRow[i * u.step];
                row[2 * i + 1] = vRow[i * v.step];
            }
            digest.update(row);
        }
        final char[] hex = "0123456789abcdef".toCharArray();
        byte[] d = digest.digest();
        char[] out = new char[d.length * 2];
        for (int n = 0; n < d.length; ++n) {
            out[2 * n] = hex[(d[n] & 0xff) >>> 4];
            out[2 * n + 1] = hex[d[n] & 15];
        }
        return new String(out);
    }

    private static boolean fast;

    private static void run(String path, boolean surfaceMode, int seekAfter, boolean inventory,
                            boolean allowDefault, boolean caps) throws Exception {
        MediaExtractor extractor = new MediaExtractor();
        MediaCodec codec = null;
        ImageReader reader = null;
        HandlerThread thread = null;
        try (FileInputStream file = new FileInputStream(path)) {
            extractor.setDataSource(file.getFD());
            MediaFormat format = null;
            for (int i = 0; i < extractor.getTrackCount(); ++i) {
                MediaFormat candidate = extractor.getTrackFormat(i);
                if ("video/avc".equals(candidate.getString(MediaFormat.KEY_MIME))) {
                    extractor.selectTrack(i);
                    format = candidate;
                    break;
                }
            }
            if (format == null) throw new IllegalArgumentException("No H.264 track");
            String normal = new MediaCodecList(MediaCodecList.REGULAR_CODECS).findDecoderForFormat(format);
            System.out.println("DEFAULT=" + normal);
            if (!allowDefault && !CODEC.equals(normal)) {
                throw new IllegalStateException("The Prospero decoder is not the default for this stream");
            }
            codec = MediaCodec.createByCodecName(CODEC);
            MediaCodecInfo info = codec.getCodecInfo();
            System.out.printf("SELECTED %s hw=%b sw=%b vendor=%b%n", codec.getName(),
                    info.isHardwareAccelerated(), info.isSoftwareOnly(), info.isVendor());
            if (!info.isHardwareAccelerated() || info.isSoftwareOnly() || !info.isVendor()) {
                throw new IllegalStateException("The codec is not reported as a vendor hardware decoder");
            }
            if (caps) {
                MediaCodecInfo.CodecCapabilities cc = info.getCapabilitiesForType("video/avc");
                MediaCodecInfo.VideoCapabilities vc = cc.getVideoCapabilities();
                System.out.println("CAPS widths=" + vc.getSupportedWidths() + " heights=" + vc.getSupportedHeights()
                        + " bitrate=" + vc.getBitrateRange() + " wAlign=" + vc.getWidthAlignment() + " hAlign=" + vc.getHeightAlignment()
                        + " blocksPerSec=" + vc.getSupportedFrameRates());
                System.out.println("CAPS size1080=" + vc.isSizeSupported(1920, 1080) + " size1088=" + vc.isSizeSupported(1920, 1088)
                        + " size1920x1072=" + vc.isSizeSupported(1920, 1072) + " size1280x720=" + vc.isSizeSupported(1280, 720)
                        + " format=" + cc.isFormatSupported(format));
                for (MediaCodecInfo.CodecProfileLevel pl : cc.profileLevels)
                    System.out.println("CAPS profile=" + pl.profile + " level=" + pl.level);
                System.out.println("CAPS format=" + format);
                return;
            }
            if (inventory) {
                System.out.println("PASS: Prospero codec instantiated by name.");
                return;
            }

            final List<String> lines = new ArrayList<>();
            final AtomicReference<Throwable> readerError = new AtomicReference<>();
            Surface surface = null;
            if (surfaceMode) {
                thread = new HandlerThread("prospero-reader");
                thread.start();
                final int w = format.getInteger(MediaFormat.KEY_WIDTH);
                final int h = format.getInteger(MediaFormat.KEY_HEIGHT);
                reader = ImageReader.newInstance(w, h, ImageFormat.YUV_420_888, 8);
                reader.setOnImageAvailableListener(r -> {
                    try (Image image = r.acquireNextImage()) {
                        if (image == null) return;
                        int[] size = new int[2];
                        String hash = fast ? "0" : hashImage(image, size);
                        if (fast) { size[0] = image.getWidth(); size[1] = image.getHeight(); }
                        synchronized (lines) {
                            lines.add(size[0] + "x" + size[1] + " " + hash + " " + image.getTimestamp() / 1000);
                            lines.notifyAll();
                        }
                    } catch (Throwable t) {
                        readerError.set(t);
                    }
                }, new Handler(thread.getLooper()));
                surface = reader.getSurface();
            } else {
                format.setInteger(MediaFormat.KEY_COLOR_FORMAT,
                        MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
            }
            codec.configure(format, surface, null, 0);
            codec.start();
            MediaCodec.BufferInfo bi = new MediaCodec.BufferInfo();
            long started = System.nanoTime();
            long deadline = started + LIMIT_NS;
            boolean inputDone = false, outputDone = false, seeked = false;
            int count = 0, sent = 0;
            while (!outputDone) {
                if (System.nanoTime() > deadline) throw new IllegalStateException("Timed out at frame " + count);
                if (readerError.get() != null) throw new IllegalStateException(readerError.get());
                int in = inputDone ? -1 : codec.dequeueInputBuffer(5_000);
                if (in >= 0) {
                    ByteBuffer bytes = codec.getInputBuffer(in);
                    if (bytes == null) throw new IllegalStateException("Missing input buffer");
                    bytes.clear();
                    int size = extractor.readSampleData(bytes, 0);
                    if (size < 0) {
                        inputDone = true;
                        codec.queueInputBuffer(in, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                    } else {
                        codec.queueInputBuffer(in, 0, size, extractor.getSampleTime(), 0);
                        extractor.advance();
                        ++sent;
                    }
                }
                int out = codec.dequeueOutputBuffer(bi, 5_000);
                if (out >= 0) {
                    boolean eos = (bi.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
                    if (surfaceMode) {
                        codec.releaseOutputBuffer(out, bi.size > 0);
                        if (bi.size > 0) {
                            ++count;
                            // Pace the producer: an ImageReader queue drops frames when the
                            // consumer is slower, which says nothing about decoder output.
                            long until = System.nanoTime() + 2_000_000_000L;
                            synchronized (lines) {
                                while (lines.size() < count && System.nanoTime() < until
                                        && readerError.get() == null) lines.wait(20);
                            }
                        }
                    } else {
                        try (Image image = codec.getOutputImage(out)) {
                            if (image != null) {
                                int[] size = new int[2];
                                String hash = fast ? "0" : hashImage(image, size);
                                if (fast) { size[0] = image.getWidth(); size[1] = image.getHeight(); }
                                lines.add(size[0] + "x" + size[1] + " " + hash + " " + bi.presentationTimeUs);
                                ++count;
                            } else if (bi.size != 0) {
                                throw new IllegalStateException("No readable image for output buffer");
                            }
                        } finally {
                            codec.releaseOutputBuffer(out, false);
                        }
                    }
                    outputDone = eos;
                    if (seekAfter > 0 && !seeked && count >= seekAfter) {
                        // Flush mid-stream and restart from the first sync sample.
                        codec.flush();
                        extractor.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC);
                        lines.add("SEEK");
                        seeked = true;
                        inputDone = false;
                        sent = 0;
                    }
                } else if (out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    System.out.println("FORMAT " + codec.getOutputFormat());
                }
            }
            if (surfaceMode) {
                long wait = System.nanoTime() + 10_000_000_000L;
                synchronized (lines) {
                    while (lines.size() < count && System.nanoTime() < wait) lines.wait(200);
                }
                if (readerError.get() != null) throw new IllegalStateException(readerError.get());
            }
            int n = 0;
            synchronized (lines) {
                for (String line : lines) {
                    if (line.equals("SEEK")) System.out.println("SEEK");
                    else System.out.println("FRAME " + n++ + " " + line.split(" ")[2] + " " + line.split(" ")[0]
                            + " " + line.split(" ")[1]);
                }
            }
            System.out.println("DONE frames=" + n + " rendered=" + count + " sent=" + sent + " elapsed_ms=" + (System.nanoTime() - started) / 1_000_000);
        } finally {
            if (codec != null) codec.release();
            if (reader != null) reader.close();
            if (thread != null) thread.quitSafely();
            extractor.release();
        }
    }

    public static void main(String[] args) {
        int result = 0;
        try {
            boolean surface = false, inventory = false, allowDefault = false, caps = false;
            int seek = 0;
            String clip = null;
            for (int i = 0; i < args.length; ++i) {
                switch (args[i]) {
                    case "--surface": surface = true; break;
                    case "--inventory": inventory = true; break;
                    case "--allow-default": allowDefault = true; break;
                    case "--fast": fast = true; break;
                    case "--caps": caps = true; allowDefault = true; break;
                    case "--seek": seek = Integer.parseInt(args[++i]); break;
                    default:
                        if (clip != null) throw new IllegalArgumentException("Unexpected argument " + args[i]);
                        clip = args[i];
                }
            }
            if (clip == null) throw new IllegalArgumentException(
                    "Usage: ProsperoMediaCodecCheck [--surface] [--seek N] [--inventory] [--allow-default] <clip>");
            run(clip, surface, seek, inventory, allowDefault, caps);
            System.out.println("PASS");
        } catch (Throwable e) {
            e.printStackTrace(System.err);
            result = 1;
        }
        System.exit(result);
    }
}
