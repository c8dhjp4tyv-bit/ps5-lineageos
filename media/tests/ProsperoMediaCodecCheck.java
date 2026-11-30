/* SPDX-License-Identifier: Apache-2.0 */
import android.graphics.Rect;
import android.media.Image;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaCodecList;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import java.io.FileInputStream;
import java.nio.ByteBuffer;
import java.security.MessageDigest;

/** Explicit-name, clear-content MediaCodec test for the 120-frame 1080p H.264 sample. */
public final class ProsperoMediaCodecCheck {
    private static final String CODEC = "c2.prospero.avc.decoder";
    private static final int WIDTH = 1920;
    private static final int HEIGHT = 1080;
    private static final long FRAME_LIMIT_NS = 30_000_000_000L;

    private static final class Plane {
        final ByteBuffer bytes;
        final int start;
        final int row;
        final int step;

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

    private static byte[] hashNv12(Image image, MessageDigest digest) {
        Rect crop = image.getCropRect();
        Image.Plane[] planes = image.getPlanes();
        if (crop.width() != WIDTH || crop.height() != HEIGHT ||
                crop.left < 0 || crop.top < 0 || ((crop.left | crop.top) & 1) != 0 || planes.length != 3) {
            throw new IllegalStateException("Unexpected 1080p image crop or planes: " + crop);
        }
        Plane y = new Plane(planes[0]);
        Plane u = new Plane(planes[1]);
        Plane v = new Plane(planes[2]);
        byte[] row = new byte[WIDTH];
        digest.reset();
        for (int r = 0; r < HEIGHT; ++r) {
            int pos = y.offset(crop.left, crop.top + r, WIDTH);
            if (y.step == 1) {
                y.bytes.position(pos);
                y.bytes.get(row, 0, WIDTH);
            } else {
                for (int i = 0; i < WIDTH; ++i) row[i] = y.bytes.get(pos + i * y.step);
            }
            digest.update(row);
        }
        for (int r = 0; r < HEIGHT / 2; ++r) {
            int up = u.offset(crop.left / 2, crop.top / 2 + r, WIDTH / 2);
            int vp = v.offset(crop.left / 2, crop.top / 2 + r, WIDTH / 2);
            for (int i = 0; i < WIDTH / 2; ++i) {
                row[2 * i] = u.bytes.get(up + i * u.step);
                row[2 * i + 1] = v.bytes.get(vp + i * v.step);
            }
            digest.update(row);
        }
        return digest.digest();
    }

    private static String hex(byte[] bytes) {
        final char[] digits = "0123456789abcdef".toCharArray();
        char[] result = new char[bytes.length * 2];
        for (int n = 0; n < bytes.length; ++n) {
            result[2 * n] = digits[(bytes[n] & 0xff) >>> 4];
            result[2 * n + 1] = digits[bytes[n] & 15];
        }
        return new String(result);
    }

    private static void decode(String path, boolean inventoryOnly) throws Exception {
        MediaExtractor extractor = new MediaExtractor();
        MediaCodec codec = null;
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
            MediaCodecList list = new MediaCodecList(MediaCodecList.REGULAR_CODECS);
            String normal = list.findDecoderForFormat(format);
            System.out.println("DEFAULT=" + normal);
            if (!"c2.android.avc.decoder".equals(normal)) {
                throw new IllegalStateException("Experimental codec must not replace the normal 1080p default");
            }
            codec = MediaCodec.createByCodecName(CODEC);
            MediaCodecInfo info = codec.getCodecInfo();
            System.out.printf("SELECTED %s hw=%b sw=%b vendor=%b%n", codec.getName(),
                    info.isHardwareAccelerated(), info.isSoftwareOnly(), info.isVendor());
            if (!CODEC.equals(codec.getName()) || !info.isHardwareAccelerated() || info.isSoftwareOnly() || !info.isVendor()) {
                throw new IllegalStateException("The selected codec is not the Prospero vendor hardware decoder");
            }
            if (inventoryOnly) {
                System.out.println("PASS: Prospero codec instantiated by name; software remains the default.");
                return;
            }
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible);
            codec.configure(format, null, null, 0);
            codec.start();
            MediaCodec.BufferInfo infoOut = new MediaCodec.BufferInfo();
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            long deadline = System.nanoTime() + FRAME_LIMIT_NS;
            boolean inputDone = false;
            boolean outputDone = false;
            int count = 0;
            while (!outputDone) {
                if (System.nanoTime() > deadline) throw new IllegalStateException("Decode timed out at frame " + count);
                int in = inputDone ? -1 : codec.dequeueInputBuffer(5_000);
                if (in >= 0) {
                    ByteBuffer bytes = codec.getInputBuffer(in);
                    if (bytes == null) throw new IllegalStateException("Missing input buffer");
                    bytes.clear();
                    int size = extractor.readSampleData(bytes, 0);
                    if (size < 0) {
                        inputDone = true;
                        codec.queueInputBuffer(in, 0, 0, 4_000_000, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                    } else {
                        codec.queueInputBuffer(in, 0, size, extractor.getSampleTime(), 0);
                        extractor.advance();
                    }
                }
                int out = codec.dequeueOutputBuffer(infoOut, 5_000);
                if (out >= 0) {
                    try (Image image = codec.getOutputImage(out)) {
                        if (image != null) {
                            System.out.printf("FRAME %d %d %s%n", count++, infoOut.presentationTimeUs,
                                    hex(hashNv12(image, digest)));
                        } else if (infoOut.size != 0) {
                            throw new IllegalStateException("No readable YUV image for output buffer");
                        }
                    } finally {
                        codec.releaseOutputBuffer(out, false);
                    }
                    outputDone = (infoOut.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0;
                }
            }
            if (count != 120) throw new IllegalStateException("Expected 120 frames, got " + count);
            System.out.println("PASS: MediaCodec delivered 120 images from the explicit Prospero AVC decoder.");
        } finally {
            if (codec != null) codec.release();
            extractor.release();
        }
    }

    public static void main(String[] args) {
        int result = 0;
        try {
            if (args.length == 1) {
                decode(args[0], false);
            } else if (args.length == 2 && "--inventory".equals(args[0])) {
                decode(args[1], true);
            } else {
                throw new IllegalArgumentException("Usage: ProsperoMediaCodecCheck [--inventory] <1080p test clip>");
            }
        } catch (Exception e) {
            e.printStackTrace(System.err);
            result = 1;
        }
        System.exit(result);
    }
}
