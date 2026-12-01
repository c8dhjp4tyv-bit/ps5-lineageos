/* SPDX-License-Identifier: Apache-2.0 */
#define LOG_TAG "ProsperoAvcComponent"

#include "ProsperoAvcComponent.h"
#include "prospero_avc.h"

#include <C2Buffer.h>
#include <C2Config.h>
#include <C2Work.h>
#include <SimpleC2Component.h>
#include <SimpleC2Interface.h>
#include <log/log.h>
#include <system/graphics.h>

#include <cstddef>
#include <cstdint>
#include <cstring>
#include <optional>
#include <unordered_set>
#include <vector>

namespace android {
namespace {

constexpr uint32_t kMaxWidth = 1920;
constexpr uint32_t kMaxHeight = 1088;
constexpr uint32_t kOutputDelay = 16;
constexpr size_t kMaxCsd = 1U << 20;

class AvcParams final : public SimpleInterface<void>::BaseParams {
public:
    explicit AvcParams(const std::shared_ptr<C2ReflectorHelper>& helper)
        : SimpleInterface<void>::BaseParams(helper, kProsperoAvcName,
              C2Component::KIND_DECODER, C2Component::DOMAIN_VIDEO, "video/avc") {
        noInputReferences();  // ProsperoAvc copies compressed input on submission.
        noOutputReferences(); // The Vulkan DPB never references the copied output blocks.
        noInputLatency();
        noTimeStretch();
        addParameter(DefineParam(mAttrib, C2_PARAMKEY_COMPONENT_ATTRIBUTES)
            .withConstValue(new C2ComponentAttributesSetting(C2Component::ATTRIB_IS_TEMPORAL))
            .build());
        addParameter(DefineParam(delay_, C2_PARAMKEY_OUTPUT_DELAY)
            .withConstValue(new C2PortActualDelayTuning::output(kOutputDelay)).build());
        addParameter(DefineParam(size_, C2_PARAMKEY_PICTURE_SIZE)
            .withDefault(new C2StreamPictureSizeInfo::output(0u, 320, 240))
            .withFields({C2F(size_, width).inRange(2, kMaxWidth, 2),
                         C2F(size_, height).inRange(2, kMaxHeight, 2)})
            .withSetter(SetPictureSize).build());
        addParameter(DefineParam(pixel_, C2_PARAMKEY_PIXEL_FORMAT)
            .withConstValue(new C2StreamPixelFormatInfo::output(0u, HAL_PIXEL_FORMAT_YCBCR_420_888))
            .build());
        addParameter(DefineParam(profile_, C2_PARAMKEY_PROFILE_LEVEL)
            .withDefault(new C2StreamProfileLevelInfo::input(0u,
                    C2Config::PROFILE_AVC_CONSTRAINED_BASELINE, C2Config::LEVEL_AVC_4_1))
            .withFields({
                C2F(profile_, profile).oneOf({
                    C2Config::PROFILE_AVC_CONSTRAINED_BASELINE, C2Config::PROFILE_AVC_BASELINE,
                    C2Config::PROFILE_AVC_MAIN, C2Config::PROFILE_AVC_CONSTRAINED_HIGH,
                    C2Config::PROFILE_AVC_PROGRESSIVE_HIGH, C2Config::PROFILE_AVC_HIGH}),
                C2F(profile_, level).oneOf({
                    C2Config::LEVEL_AVC_1, C2Config::LEVEL_AVC_1B, C2Config::LEVEL_AVC_1_1,
                    C2Config::LEVEL_AVC_1_2, C2Config::LEVEL_AVC_1_3, C2Config::LEVEL_AVC_2,
                    C2Config::LEVEL_AVC_2_1, C2Config::LEVEL_AVC_2_2, C2Config::LEVEL_AVC_3,
                    C2Config::LEVEL_AVC_3_1, C2Config::LEVEL_AVC_3_2, C2Config::LEVEL_AVC_4,
                    C2Config::LEVEL_AVC_4_1, C2Config::LEVEL_AVC_4_2})})
            .withSetter(SetProfileLevel).build());
        addParameter(DefineParam(maxInput_, C2_PARAMKEY_INPUT_MAX_BUFFER_SIZE)
            .withConstValue(new C2StreamMaxBufferSizeInfo::input(0u, 4U << 20)).build());
    }
private:
    static C2R SetProfileLevel(bool, C2P<C2StreamProfileLevelInfo::input>& me) {
        C2R result = C2R::Ok();
        if (!me.F(me.v.profile).supportsNow(me.v.profile)) {
            result = result.plus(C2SettingResultBuilder::BadValue(me.F(me.v.profile)));
        }
        if (!me.F(me.v.level).supportsNow(me.v.level)) {
            result = result.plus(C2SettingResultBuilder::BadValue(me.F(me.v.level)));
        }
        return result;
    }

    static C2R SetPictureSize(bool, const C2P<C2StreamPictureSizeInfo::output>& old,
                             C2P<C2StreamPictureSizeInfo::output>& next) {
        C2R result = C2R::Ok();
        if (!next.F(next.v.width).supportsAtAll(next.v.width)) {
            result = result.plus(C2SettingResultBuilder::BadValue(next.F(next.v.width)));
            next.set().width = old.v.width;
        }
        if (!next.F(next.v.height).supportsAtAll(next.v.height)) {
            result = result.plus(C2SettingResultBuilder::BadValue(next.F(next.v.height)));
            next.set().height = old.v.height;
        }
        return result;
    }

    std::shared_ptr<C2PortActualDelayTuning::output> delay_;
    std::shared_ptr<C2StreamPictureSizeInfo::output> size_;
    std::shared_ptr<C2StreamPixelFormatInfo::output> pixel_;
    std::shared_ptr<C2StreamProfileLevelInfo::input> profile_;
    std::shared_ptr<C2StreamMaxBufferSizeInfo::input> maxInput_;
};

// Gralloc may return planar YV12 or a layout with shared chroma storage.
// C2GraphicView provides separate channel pointers and strides for both.
bool copyPlane(uint8_t* dst, const C2PlaneInfo& layout, const uint8_t* src,
               int stride, int sourceStep, int cols, int rows) {
    if (!dst || !src || layout.colInc <= 0 || layout.rowInc <= 0 ||
        layout.allocatedDepth != 8 ||
        static_cast<int64_t>(layout.rowInc) < 1 + static_cast<int64_t>(cols - 1) * layout.colInc) {
        return false;
    }
    for (int y = 0; y < rows; ++y) {
        if (layout.colInc == 1 && sourceStep == 1) {
            std::memcpy(dst, src, static_cast<size_t>(cols));
        } else {
            for (int x = 0; x < cols; ++x) {
                dst[static_cast<ptrdiff_t>(x) * layout.colInc] = src[x * sourceStep];
            }
        }
        if (y + 1 < rows) {
            dst += layout.rowInc;
            src += stride;
        }
    }
    return true;
}

void fill(const C2Work& work, C2FrameData& output, C2FrameData::flags_t flags,
          const std::shared_ptr<C2Buffer>& buffer) {
    output.flags = flags;
    output.ordinal = work.input.ordinal;
    output.buffers.clear();
    if (buffer && !(work.input.flags & C2FrameData::FLAG_DROP_FRAME)) output.buffers.push_back(buffer);
}

class ProsperoAvcComponent final : public SimpleC2Component {
public:
    ProsperoAvcComponent(c2_node_id_t id, const std::shared_ptr<C2ReflectorHelper>& reflector)
        : SimpleC2Component(std::make_shared<SimpleInterface<AvcParams>>(
              kProsperoAvcName, id, std::make_shared<AvcParams>(reflector))) {}

protected:
    c2_status_t onInit() override { return C2_OK; }
    c2_status_t onStop() override { onRelease(); return C2_OK; }
    void onReset() override { onRelease(); }
    void onRelease() override {
        decoder_.reset();
        csd_.clear();
        pending_.clear();
        width_ = height_ = 0;
        ended_ = failed_ = false;
    }
    c2_status_t onFlush_sm() override {
        if (decoder_) prospero_avc_flush(decoder_.get());
        pending_.clear(); // SimpleC2Component returns pending work to the caller of flush.
        width_ = height_ = 0;
        ended_ = failed_ = false;
        return C2_OK;
    }

    void process(const std::unique_ptr<C2Work>& work, const std::shared_ptr<C2BlockPool>& pool) override {
        work->result = C2_OK;
        work->workletsProcessed = 0;
        if (work->worklets.size() != 1 || !work->worklets.front()) {
            work->result = C2_BAD_VALUE;
            return;
        }
        if (failed_ || ended_) { work->result = C2_BAD_STATE; return; }
        auto& output = work->worklets.front()->output;
        fill(*work, output, static_cast<C2FrameData::flags_t>(0), nullptr);
        output.configUpdate.clear();
        const bool eos = work->input.flags & C2FrameData::FLAG_END_OF_STREAM;
        const bool config = work->input.flags & C2FrameData::FLAG_CODEC_CONFIG;
        const uint64_t id = work->input.ordinal.frameIndex.peekull();
        if (pending_.count(id)) { fail(work.get(), C2_BAD_VALUE); return; }

        std::optional<C2ReadView> view;
        if (!work->input.buffers.empty()) {
            if (work->input.buffers.size() != 1) { fail(work.get(), C2_BAD_VALUE); return; }
            if (work->input.buffers.front()) {
                const auto blocks = work->input.buffers.front()->data().linearBlocks();
                if (blocks.size() != 1) { fail(work.get(), C2_BAD_VALUE); return; }
                view.emplace(blocks.front().map().get());
                if (view->error() != C2_OK) { fail(work.get(), view->error()); return; }
            }
        }
        const size_t size = view ? view->capacity() : 0;
        const uint8_t* bytes = size ? view->data() : nullptr;
        if (size && !bytes) { fail(work.get(), C2_BAD_VALUE); return; }

        if (config) {
            if (decoder_ || eos || !size || size > kMaxCsd - csd_.size()) {
                fail(work.get(), C2_BAD_VALUE);
                return;
            }
            csd_.insert(csd_.end(), bytes, bytes + size);
            work->workletsProcessed = 1;
            return;
        }
        if (size) {
            if (!decoder_) {
                ProsperoAvc* backend = nullptr;
                int rc = prospero_avc_open(&backend, 0, 0, csd_.data(), csd_.size());
                if (rc != PROSPERO_AVC_OK) { fail(work.get(), backendError(rc)); return; }
                decoder_.reset(backend);
            }
            auto send = [&]() {
                return prospero_avc_send(decoder_.get(), bytes, size,
                                         work->input.ordinal.timestamp.peekll(), INT64_MIN, id);
            };
            bool backendEos = false;
            int rc = send();
            if (rc == PROSPERO_AVC_AGAIN) {
                c2_status_t status = collect(&work, pool, &backendEos);
                if (status != C2_OK || backendEos) {
                    fail(work.get(), status != C2_OK ? status : C2_CORRUPTED);
                    return;
                }
                rc = send();
            }
            if (rc != PROSPERO_AVC_OK) { fail(work.get(), backendError(rc)); return; }
            pending_.insert(id);
            c2_status_t status = collect(&work, pool, &backendEos);
            if (status != C2_OK || backendEos) {
                fail(work.get(), status != C2_OK ? status : C2_CORRUPTED);
                return;
            }
        }
        if (eos) {
            c2_status_t status = finishStream(&work, pool);
            if (status != C2_OK) { fail(work.get(), status); return; }
            fill(*work, output, C2FrameData::FLAG_END_OF_STREAM, nullptr);
            work->workletsProcessed = 1;
            ended_ = true;
        } else if (!size) {
            work->workletsProcessed = 1;
        }
    }

    c2_status_t drain(uint32_t mode, const std::shared_ptr<C2BlockPool>& pool) override {
        if (mode == NO_DRAIN) return C2_OK;
        // Use a flagged EOS work item for terminal drain. A drain request without
        // EOS cannot safely submit a null packet and preserve the H.264 DPB.
        if (mode == DRAIN_COMPONENT_NO_EOS && pending_.empty() && !failed_) return C2_OK;
        (void)pool;
        return C2_OMITTED;
    }

private:
    static c2_status_t backendError(int rc) {
        ALOGE("Prospero hardware AVC backend error: %d", rc);
        return C2_CORRUPTED;
    }

    void fail(C2Work* current, c2_status_t status) {
        failed_ = true;
        for (uint64_t id : pending_) {
            if (current && id == current->input.ordinal.frameIndex.peekull()) continue;
            finish(id, [status](const std::unique_ptr<C2Work>& delayed) { delayed->result = status; });
        }
        pending_.clear();
        if (current) {
            current->result = status;
            current->workletsProcessed = 0;
            if (!current->worklets.empty() && current->worklets.front()) {
                current->worklets.front()->output.buffers.clear();
            }
        }
    }

    c2_status_t copyFrame(const ProsperoAvcFrame& frame, const std::shared_ptr<C2BlockPool>& pool,
                          std::shared_ptr<C2Buffer>* buffer) {
        if (!pool || frame.width < 2 || frame.height < 2 ||
            static_cast<uint32_t>(frame.width) > kMaxWidth || static_cast<uint32_t>(frame.height) > kMaxHeight) {
            return C2_BAD_VALUE;
        }
        std::shared_ptr<C2GraphicBlock> block;
        const uint32_t width = static_cast<uint32_t>(frame.width);
        const uint32_t height = static_cast<uint32_t>(frame.height);
        // Prospero minigbm resolves flexible 4:2:0 to NV12. Its luma and
        // interleaved chroma pitches are both compatible with GFX10 linear import.
        c2_status_t status = pool->fetchGraphicBlock(width, height,
            HAL_PIXEL_FORMAT_YCBCR_420_888,
            {C2MemoryUsage::CPU_READ, C2MemoryUsage::CPU_WRITE}, &block);
        if (status != C2_OK) return status;
        if (!block) return C2_NO_MEMORY;
        {
            C2GraphicView view = block->map().get();
            if (view.error() != C2_OK) return view.error();
            const auto layout = view.layout();
            const auto data = view.data();
            const auto y = C2PlanarLayout::PLANE_Y;
            const auto u = C2PlanarLayout::PLANE_U;
            const auto v = C2PlanarLayout::PLANE_V;
            if (!data || layout.type != C2PlanarLayout::TYPE_YUV || layout.numPlanes < 3 ||
                view.width() < width || view.height() < height ||
                !copyPlane(data[y], layout.planes[y], frame.y, frame.stride_y, 1, frame.width, frame.height) ||
                !copyPlane(data[u], layout.planes[u], frame.uv, frame.stride_uv, 2, frame.width / 2, frame.height / 2) ||
                !copyPlane(data[v], layout.planes[v], frame.uv + 1, frame.stride_uv, 2, frame.width / 2, frame.height / 2)) {
                return C2_CORRUPTED;
            }
        }
        *buffer = createGraphicBuffer(block, C2Rect(width, height));
        return *buffer ? C2_OK : C2_NO_MEMORY;
    }

    c2_status_t collect(const std::unique_ptr<C2Work>* current, const std::shared_ptr<C2BlockPool>& pool,
                        bool* backendEos) {
        *backendEos = false;
        for (;;) {
            ProsperoAvcFrame frame{};
            const int rc = prospero_avc_receive(decoder_.get(), &frame);
            if (rc == PROSPERO_AVC_AGAIN) return C2_OK;
            if (rc == PROSPERO_AVC_END) { *backendEos = true; return C2_OK; }
            if (rc != PROSPERO_AVC_OK) return backendError(rc);
            if (pending_.count(frame.work_id) != 1) return C2_CORRUPTED;
            std::shared_ptr<C2Buffer> buffer;
            c2_status_t status = copyFrame(frame, pool, &buffer);
            if (status != C2_OK) return status;
            const bool changed = frame.width != width_ || frame.height != height_;
            const C2StreamPictureSizeInfo::output size(0u, frame.width, frame.height);
            if (changed) {
                auto copiedSize = size;
                std::vector<std::unique_ptr<C2SettingResult>> failures;
                status = intf()->config_vb({&copiedSize}, C2_MAY_BLOCK, &failures);
                if (status != C2_OK) return status;
                width_ = frame.width;
                height_ = frame.height;
            }
            const bool isCurrent = current && (*current)->input.ordinal.frameIndex.peekull() == frame.work_id;
            const bool appendEos = isCurrent && ((*current)->input.flags & C2FrameData::FLAG_END_OF_STREAM);
            const auto complete = [buffer, size, changed, appendEos](const std::unique_ptr<C2Work>& work) {
                auto& out = work->worklets.front()->output;
                fill(*work, out, appendEos ? C2FrameData::FLAG_INCOMPLETE : static_cast<C2FrameData::flags_t>(0), buffer);
                if (changed) out.configUpdate.push_back(C2Param::Copy(size));
                work->result = C2_OK;
                work->workletsProcessed = 1;
            };
            pending_.erase(frame.work_id);
            if (appendEos) cloneAndSend(frame.work_id, *current, complete);
            else if (isCurrent) complete(*current);
            else finish(frame.work_id, complete);
        }
    }

    c2_status_t finishStream(const std::unique_ptr<C2Work>* current, const std::shared_ptr<C2BlockPool>& pool) {
        if (!decoder_) return C2_OK;
        int rc = prospero_avc_drain(decoder_.get());
        bool backendEos = false;
        if (rc == PROSPERO_AVC_AGAIN) {
            c2_status_t status = collect(current, pool, &backendEos);
            if (status != C2_OK || backendEos) return status != C2_OK ? status : C2_CORRUPTED;
            rc = prospero_avc_drain(decoder_.get());
        }
        if (rc != PROSPERO_AVC_OK) return backendError(rc);
        c2_status_t status = collect(current, pool, &backendEos);
        if (status != C2_OK) return status;
        return backendEos && pending_.empty() ? C2_OK : C2_CORRUPTED;
    }

    std::unique_ptr<ProsperoAvc, decltype(&prospero_avc_close)> decoder_{nullptr, prospero_avc_close};
    std::vector<uint8_t> csd_;
    std::unordered_set<uint64_t> pending_;
    int width_ = 0;
    int height_ = 0;
    bool ended_ = false;
    bool failed_ = false;
};

}  // namespace

std::shared_ptr<C2Component> makeProsperoAvcComponent(
        c2_node_id_t id, const std::shared_ptr<C2ReflectorHelper>& reflector) {
    return std::make_shared<ProsperoAvcComponent>(id, reflector);
}

std::shared_ptr<C2ComponentInterface> makeProsperoAvcInterface(
        c2_node_id_t id, const std::shared_ptr<C2ReflectorHelper>& reflector) {
    return std::make_shared<SimpleInterface<AvcParams>>(kProsperoAvcName, id,
                                                       std::make_shared<AvcParams>(reflector));
}

}  // namespace android
