/* SPDX-License-Identifier: Apache-2.0 */
/* Offline check: hash visible Y and UV rows and replay after flushing. */
#include "prospero_avc.h"

#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <libavformat/avformat.h>
#include <libavutil/error.h>
#include <libavutil/mathematics.h>
#include <libavutil/mem.h>
#include <libavutil/sha.h>

typedef struct Check {
    struct AVSHA *sha;
    int pass;
    int frames;
    int width;
    int height;
    int64_t previous_pts;
    int64_t packet_pts[120];
    unsigned char seen_work[120];
    size_t packets;
} Check;

static int output_frame(Check *check, const ProsperoAvcFrame *frame) {
    if (frame->width != check->width || frame->height != check->height ||
        frame->pts_us == INT64_MIN || (check->frames && frame->pts_us <= check->previous_pts)) {
        return AVERROR_INVALIDDATA;
    }
    if (frame->work_id >= check->packets || check->seen_work[frame->work_id] ||
        frame->pts_us != check->packet_pts[frame->work_id]) return AVERROR_INVALIDDATA;
    check->seen_work[frame->work_id] = 1;
    uint8_t digest[32];
    av_sha_init(check->sha, 256);
    for (int row = 0; row < frame->height; row++) {
        av_sha_update(check->sha, frame->y + (size_t)row * frame->stride_y, (unsigned)frame->width);
    }
    for (int row = 0; row < frame->height / 2; row++) {
        av_sha_update(check->sha, frame->uv + (size_t)row * frame->stride_uv, (unsigned)frame->width);
    }
    av_sha_final(check->sha, digest);
    printf("FRAME %d %d %" PRId64 " ", check->pass, check->frames++, frame->pts_us);
    for (size_t i = 0; i < sizeof(digest); ++i) printf("%02x", digest[i]);
    putchar('\n');
    check->previous_pts = frame->pts_us;
    return 0;
}

static int collect(ProsperoAvc *decoder, Check *check) {
    for (;;) {
        ProsperoAvcFrame frame;
        int ret = prospero_avc_receive(decoder, &frame);
        if (ret != PROSPERO_AVC_OK) return ret;
        ret = output_frame(check, &frame);
        if (ret < 0) return ret;
    }
}

static int decode_pass(AVFormatContext *format, int index, ProsperoAvc *decoder, Check *check) {
    AVPacket *packet = av_packet_alloc();
    if (!packet) return AVERROR(ENOMEM);
    int ret;
    while ((ret = av_read_frame(format, packet)) >= 0) {
        if (packet->stream_index == index) {
            const AVRational usec = {1, 1000000};
            AVRational tb = format->streams[index]->time_base;
            int64_t pts = packet->pts == AV_NOPTS_VALUE ? INT64_MIN : av_rescale_q(packet->pts, tb, usec);
            int64_t dts = packet->dts == AV_NOPTS_VALUE ? INT64_MIN : av_rescale_q(packet->dts, tb, usec);
            if (check->packets >= sizeof(check->packet_pts) / sizeof(check->packet_pts[0])) {
                ret = AVERROR_INVALIDDATA;
                goto out;
            }
            uint64_t id = check->packets;
            ret = prospero_avc_send(decoder, packet->data, (size_t)packet->size, pts, dts, id);
            while (ret == PROSPERO_AVC_AGAIN) {
                int before = check->frames;
                ret = collect(decoder, check);
                if (ret != PROSPERO_AVC_AGAIN || check->frames == before) {
                    if (ret >= 0) ret = AVERROR_INVALIDDATA;
                    goto out;
                }
                ret = prospero_avc_send(decoder, packet->data, (size_t)packet->size, pts, dts, id);
            }
            if (ret != PROSPERO_AVC_OK) goto unexpected;
            check->packet_pts[check->packets++] = pts;
            ret = collect(decoder, check);
            if (ret != PROSPERO_AVC_AGAIN) goto unexpected;
        }
        av_packet_unref(packet);
    }
    if (ret != AVERROR_EOF) goto out;
    ret = prospero_avc_drain(decoder);
    if (ret != PROSPERO_AVC_OK) goto unexpected;
    ret = collect(decoder, check);
    if (ret != PROSPERO_AVC_END) goto unexpected;
    ret = 0;
    goto out;

unexpected:
    if (ret >= 0) ret = AVERROR_INVALIDDATA;
out:
    av_packet_free(&packet);
    return ret;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "Usage: %s <1080p H.264 MP4>\n", argv[0]);
        return 2;
    }
    AVFormatContext *format = NULL;
    ProsperoAvc *decoder = NULL;
    Check check = {0};
    int ret = avformat_open_input(&format, argv[1], NULL, NULL);
    if (ret < 0) goto out;
    int index = av_find_best_stream(format, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (index < 0) {
        ret = index;
        goto out;
    }
    const AVCodecParameters *par = format->streams[index]->codecpar;
    ret = AVERROR_INVALIDDATA;
    if (par->codec_id != AV_CODEC_ID_H264 || par->width != 1920 || par->height != 1080) goto out;
    check = (Check){.sha = av_sha_alloc(), .width = par->width, .height = par->height};
    if (!check.sha) { ret = AVERROR(ENOMEM); goto out; }
    ret = prospero_avc_open(&decoder, par->width, par->height, par->extradata, (size_t)par->extradata_size);
    if (ret < 0) goto out;
    for (check.pass = 1; check.pass <= 2; ++check.pass) {
        check.frames = 0;
        check.packets = 0;
        memset(check.seen_work, 0, sizeof(check.seen_work));
        check.previous_pts = INT64_MIN;
        ret = decode_pass(format, index, decoder, &check);
        if (ret < 0) goto out;
        if (check.frames != 120) { ret = AVERROR_INVALIDDATA; goto out; }
        if (check.pass == 1) {
            ret = av_seek_frame(format, index, 0, AVSEEK_FLAG_BACKWARD);
            if (ret < 0) goto out;
            prospero_avc_flush(decoder);
        }
    }
    puts("PASS: decoded two 120-frame passes, including flush and replay.");
out:
    if (ret < 0) {
        char description[AV_ERROR_MAX_STRING_SIZE];
        av_strerror(ret, description, sizeof(description));
        fprintf(stderr, "VCN check failed: %s (%d)\n", description, ret);
    }
    av_free(check.sha);
    prospero_avc_close(decoder);
    avformat_close_input(&format);
    return ret < 0;
}
