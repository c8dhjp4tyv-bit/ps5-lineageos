/* SPDX-License-Identifier: Apache-2.0 */
#ifndef PROSPERO_AVC_H
#define PROSPERO_AVC_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ProsperoAvc ProsperoAvc;

enum {
    PROSPERO_AVC_OK = 0,
    PROSPERO_AVC_AGAIN = 1,
    PROSPERO_AVC_END = 2,
};

/* Nonnegative return values are above; negative values are FFmpeg errors.
 * Calls for the same decoder must be serialized. Output is 8-bit NV12. */
typedef struct ProsperoAvcFrame {
    int width;
    int height;
    int stride_y;
    int stride_uv;
    const uint8_t *y;
    const uint8_t *uv;
    /* Microseconds, or INT64_MIN if unavailable. */
    int64_t pts_us;
    /* Caller-supplied packet identity, preserved across frame reordering. */
    uint64_t work_id;
} ProsperoAvcFrame;

/* width/height and codec configuration may be omitted (0/0 and NULL/0) for
 * Annex B streams with in-band parameter sets. AVCC extradata is optional
 * for Annex B and required when submitting length-prefixed access units. */
int prospero_avc_open(ProsperoAvc **decoder, int width, int height,
                      const uint8_t *extradata, size_t extradata_size);
void prospero_avc_close(ProsperoAvc *decoder);

/* Submits one complete access unit, copying its bytes. If it returns AGAIN,
 * receive available frames before resubmitting the same packet. */
int prospero_avc_send(ProsperoAvc *decoder, const uint8_t *data, size_t size,
                      int64_t pts_us, int64_t dts_us, uint64_t work_id);
/* After a successful drain, receive until END. */
int prospero_avc_drain(ProsperoAvc *decoder);
/* y and uv are borrowed until the next receive, flush or close. */
int prospero_avc_receive(ProsperoAvc *decoder, ProsperoAvcFrame *frame);
/* Discards buffered frames. The next input must be a random access point. */
void prospero_avc_flush(ProsperoAvc *decoder);

#ifdef __cplusplus
}
#endif
#endif
