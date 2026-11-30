/* SPDX-License-Identifier: Apache-2.0 */
#include "ProsperoAvcComponent.h"

#include <C2PlatformSupport.h>
#include <android-base/logging.h>
#include <android/binder_manager.h>
#include <android/binder_process.h>
#include <codec2/aidl/ComponentStore.h>
#include <minijail.h>
#include <util/C2InterfaceHelper.h>

#include <csignal>
#include <memory>
#include <vector>

namespace {

namespace c2aidl = ::aidl::android::hardware::media::c2;
constexpr char kStoreInstance[] = "android.hardware.media.c2.IComponentStore/default";
constexpr char kSeccomp[] = "/vendor/etc/seccomp_policy/android.hardware.media.c2-default-seccomp_policy";
constexpr char kExtendedSeccomp[] = "/vendor/etc/seccomp_policy/android.hardware.media.c2-extended-seccomp_policy";
constexpr C2Component::rank_t kTestRank = 4096;

class ProsperoStore final : public C2ComponentStore {
public:
    ProsperoStore()
        : platform_(android::GetCodec2PlatformComponentStore()),
          reflector_(std::static_pointer_cast<C2ReflectorHelper>(platform_->getParamReflector())) {}

    C2String getName() const override { return "default"; }

    c2_status_t createComponent(C2String name, std::shared_ptr<C2Component>* component) override {
        if (!component) return C2_BAD_VALUE;
        component->reset();
        if (name != android::kProsperoAvcName) return C2_NOT_FOUND;
        *component = android::makeProsperoAvcComponent(0, reflector_);
        return *component ? C2_OK : C2_NO_MEMORY;
    }

    c2_status_t createInterface(C2String name, std::shared_ptr<C2ComponentInterface>* intf) override {
        if (!intf) return C2_BAD_VALUE;
        intf->reset();
        if (name != android::kProsperoAvcName) return C2_NOT_FOUND;
        *intf = android::makeProsperoAvcInterface(0, reflector_);
        return *intf ? C2_OK : C2_NO_MEMORY;
    }

    std::vector<std::shared_ptr<const C2Component::Traits>> listComponents() override {
        auto traits = std::make_shared<C2Component::Traits>();
        traits->name = android::kProsperoAvcName;
        traits->domain = C2Component::DOMAIN_VIDEO;
        traits->kind = C2Component::KIND_DECODER;
        traits->rank = kTestRank;
        traits->mediaType = "video/avc";
        traits->owner = "default";
        return {traits};
    }

    c2_status_t copyBuffer(std::shared_ptr<C2GraphicBuffer>, std::shared_ptr<C2GraphicBuffer>) override {
        return C2_OMITTED;
    }

    // Use the platform store's allocator configuration, but do not expose any
    // of its components through this vendor instance.
    c2_status_t query_sm(const std::vector<C2Param*>& stack,
                        const std::vector<C2Param::Index>& indices,
                        std::vector<std::unique_ptr<C2Param>>* params) const override {
        return platform_->query_sm(stack, indices, params);
    }

    c2_status_t config_sm(const std::vector<C2Param*>& params,
                         std::vector<std::unique_ptr<C2SettingResult>>* failures) override {
        return platform_->config_sm(params, failures);
    }

    std::shared_ptr<C2ParamReflector> getParamReflector() const override { return reflector_; }

    c2_status_t querySupportedParams_nb(std::vector<std::shared_ptr<C2ParamDescriptor>>* params) const override {
        return platform_->querySupportedParams_nb(params);
    }

    c2_status_t querySupportedValues_sm(std::vector<C2FieldSupportedValuesQuery>& fields) const override {
        return platform_->querySupportedValues_sm(fields);
    }

private:
    std::shared_ptr<C2ComponentStore> platform_;
    std::shared_ptr<C2ReflectorHelper> reflector_;
};

} // namespace

int main() {
    std::signal(SIGPIPE, SIG_IGN);
    android::SetUpMinijail(kSeccomp, kExtendedSeccomp);
    ABinderProcess_setThreadPoolMaxThreadCount(8);
    ABinderProcess_startThreadPool();
    auto binderStore = ::ndk::SharedRefBase::make<c2aidl::utils::ComponentStore>(std::make_shared<ProsperoStore>());
    const binder_status_t status = AServiceManager_addService(binderStore->asBinder().get(), kStoreInstance);
    if (status != STATUS_OK) {
        LOG(ERROR) << "Cannot register Prospero Codec2 test store: " << status;
        return 1;
    }
    LOG(INFO) << "Prospero AVC test store registered as " << kStoreInstance;
    ABinderProcess_joinThreadPool();
    return 0;
}
