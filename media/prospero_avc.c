/* SPDX-License-Identifier: Apache-2.0 */
#include "prospero_avc.h"

#include <errno.h>
#include <stdlib.h>
#include <string.h>

#include <libavcodec/avcodec.h>
#include <libavutil/error.h>
#include <libavutil/hwcontext.h>
#include <libavutil/hwcontext_vulkan.h>
#include <libavutil/mem.h>

#define PROSPERO_AVC_MAX_DIMENSION 4096
#define PROSPERO_AVC_MAX_CSD (1U << 20)
#define PROSPERO_AVC_MAX_AU (16U << 20)

struct ProsperoAvc {
    AVCodecContext *codec;
    AVFrame *vulkan;
    AVFrame *nv12;
};

static int normalize_result(int result) {
    if (result == AVERROR(EAGAIN)) return PROSPERO_AVC_AGAIN;
    if (result == AVERROR_EOF) return PROSPERO_AVC_END;
    return result;
}

static enum AVPixelFormat choose_vulkan(AVCodecContext *context, const enum AVPixelFormat *formats) {
    (void)context;
    for (; *formats != AV_PIX_FMT_NONE; ++formats) {
        if (*formats == AV_PIX_FMT_VULKAN) return *formats;
    }
    return AV_PIX_FMT_NONE;  /* Never substitute a software decoder. */
}

static int open_device(AVBufferRef **device) {
    int ret = av_hwdevice_ctx_create(device, AV_HWDEVICE_TYPE_VULKAN,
                                    "AMD Radeon Graphics (RADV GFX1013)", NULL, 0);
    if (ret < 0) return ret;
    const AVHWDeviceContext *hw = (const AVHWDeviceContext *)(*device)->data;
    const AVVulkanDeviceContext *vk = hw->hwctx;
    VkPhysicalDeviceProperties properties;
    vkGetPhysicalDeviceProperties(vk->phys_dev, &properties);
    if (properties.vendorID != 0x1002 || properties.deviceID != 0x13db) {
        av_buffer_unref(device);
        return AVERROR(ENODEV);
    }
    return 0;
}

static int valid_dimensions(int width, int height) {
    return width > 0 && height > 0 && width <= PROSPERO_AVC_MAX_DIMENSION &&
           height <= PROSPERO_AVC_MAX_DIMENSION && !(width & 1) && !(height & 1);
}

int prospero_avc_open(ProsperoAvc **decoder, int width, int height,
                      const uint8_t *extradata, size_t extradata_size) {
    if (!decoder) return AVERROR(EINVAL);
    *decoder = NULL;
    if (((width || height) && !valid_dimensions(width, height)) ||
        (extradata_size && !extradata) || extradata_size > PROSPERO_AVC_MAX_CSD) {
        return AVERROR(EINVAL);
    }
    const AVCodec *avc = avcodec_find_decoder(AV_CODEC_ID_H264);
    if (!avc) return AVERROR_DECODER_NOT_FOUND;
    int has_vulkan = 0;
    for (int i = 0; ; ++i) {
        const AVCodecHWConfig *config = avcodec_get_hw_config(avc, i);
        if (!config) break;
        if (config->device_type == AV_HWDEVICE_TYPE_VULKAN && config->pix_fmt == AV_PIX_FMT_VULKAN &&
            (config->methods & AV_CODEC_HW_CONFIG_METHOD_HW_DEVICE_CTX)) {
            has_vulkan = 1;
            break;
        }
    }
    if (!has_vulkan) return AVERROR(ENOSYS);

    ProsperoAvc *s = calloc(1, sizeof(*s));
    if (!s) return AVERROR(ENOMEM);
    s->codec = avcodec_alloc_context3(avc);
    s->vulkan = av_frame_alloc();
    s->nv12 = av_frame_alloc();
    int ret = AVERROR(ENOMEM);
    if (!s->codec || !s->vulkan || !s->nv12) goto fail;

    s->codec->width = width;
    s->codec->height = height;
    s->codec->max_pixels = (int64_t)PROSPERO_AVC_MAX_DIMENSION * PROSPERO_AVC_MAX_DIMENSION;
    s->codec->thread_count = 1;
    s->codec->pkt_timebase = (AVRational){1, 1000000};
    s->codec->flags |= AV_CODEC_FLAG_COPY_OPAQUE;
    s->codec->get_format = choose_vulkan;
    if (extradata_size) {
        s->codec->extradata = av_mallocz(extradata_size + AV_INPUT_BUFFER_PADDING_SIZE);
        if (!s->codec->extradata) goto fail;
        memcpy(s->codec->extradata, extradata, extradata_size);
        s->codec->extradata_size = (int)extradata_size;
    }
    ret = open_device(&s->codec->hw_device_ctx);
    if (ret < 0) goto fail;
    ret = avcodec_open2(s->codec, avc, NULL);
    if (ret < 0) goto fail;
    *decoder = s;
    return PROSPERO_AVC_OK;

fail:
    prospero_avc_close(s);
    return ret;
}

void prospero_avc_close(ProsperoAvc *decoder) {
    if (!decoder) return;
    av_frame_free(&decoder->nv12);
    av_frame_free(&decoder->vulkan);
    avcodec_free_context(&decoder->codec);
    free(decoder);
}

int prospero_avc_send(ProsperoAvc *decoder, const uint8_t *data, size_t size,
                      int64_t pts_us, int64_t dts_us, uint64_t work_id) {
    if (!decoder || !data || !size || size > PROSPERO_AVC_MAX_AU) return AVERROR(EINVAL);
    AVPacket *packet = av_packet_alloc();
    if (!packet) return AVERROR(ENOMEM);
    int ret = av_new_packet(packet, (int)size);
    if (ret >= 0) {
        packet->opaque_ref = av_buffer_alloc(sizeof(work_id));
        if (!packet->opaque_ref) {
            ret = AVERROR(ENOMEM);
        } else {
            memcpy(packet->opaque_ref->data, &work_id, sizeof(work_id));
            memcpy(packet->data, data, size);
            packet->pts = pts_us;
            packet->dts = dts_us;
            ret = avcodec_send_packet(decoder->codec, packet);
        }
    }
    av_packet_free(&packet);
    return normalize_result(ret);
}

int prospero_avc_drain(ProsperoAvc *decoder) {
    return decoder ? normalize_result(avcodec_send_packet(decoder->codec, NULL)) : AVERROR(EINVAL);
}

int prospero_avc_receive(ProsperoAvc *decoder, ProsperoAvcFrame *frame) {
    if (!decoder || !frame) return AVERROR(EINVAL);
    *frame = (ProsperoAvcFrame){0};
    av_frame_unref(decoder->nv12);
    AVFrame *hw = decoder->vulkan;
    int ret = avcodec_receive_frame(decoder->codec, hw);
    if (ret != 0) return normalize_result(ret);
    if (hw->format != AV_PIX_FMT_VULKAN || !hw->hw_frames_ctx || !valid_dimensions(hw->width, hw->height)) {
        av_frame_unref(hw);
        return AVERROR(ENOTSUP);
    }
    if (!hw->opaque_ref || hw->opaque_ref->size != sizeof(uint64_t)) {
        av_frame_unref(hw);
        return AVERROR_INVALIDDATA;
    }
    uint64_t work_id;
    memcpy(&work_id, hw->opaque_ref->data, sizeof(work_id));
    int64_t pts = hw->best_effort_timestamp;
    AVFrame *nv12 = decoder->nv12;
    nv12->format = AV_PIX_FMT_NV12;
    ret = av_hwframe_transfer_data(nv12, hw, 0);
    av_frame_unref(hw);
    if (ret < 0) return ret;
    if (!nv12->data[0] || !nv12->data[1] || nv12->linesize[0] < nv12->width || nv12->linesize[1] < nv12->width) {
        return AVERROR(EIO);
    }
    *frame = (ProsperoAvcFrame){
        .width = nv12->width, .height = nv12->height,
        .stride_y = nv12->linesize[0], .stride_uv = nv12->linesize[1],
        .y = nv12->data[0], .uv = nv12->data[1], .pts_us = pts, .work_id = work_id,
    };
    return PROSPERO_AVC_OK;
}

void prospero_avc_flush(ProsperoAvc *decoder) {
    if (!decoder) return;
    av_frame_unref(decoder->nv12);
    av_frame_unref(decoder->vulkan);
    avcodec_flush_buffers(decoder->codec);
}
