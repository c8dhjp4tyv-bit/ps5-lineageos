# AMD cyan_skillfish2 GPU firmware (from linux-firmware, redistributable). PS5 Slim = 1002:13DB.
PRODUCT_COPY_FILES += \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_ce.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_ce.bin \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_me.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_me.bin \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_mec.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_mec.bin \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_mec2.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_mec2.bin \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_pfp.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_pfp.bin \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_rlc.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_rlc.bin \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_sdma.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_sdma.bin \
    vendor/sony/prospero/proprietary/vendor/firmware/amdgpu/cyan_skillfish2_sdma1.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/amdgpu/cyan_skillfish2_sdma1.bin

PRODUCT_COPY_FILES += \
    vendor/sony/prospero/proprietary/vendor/firmware/nxp/pcieuartiw620_combo_v1.bin:$(TARGET_COPY_OUT_VENDOR)/firmware/nxp/pcieuartiw620_combo_v1.bin

# Trusted adb host key (local only, not part of the published device tree)
ifneq ($(wildcard vendor/sony/prospero/adb_keys),)
PRODUCT_ADB_KEYS := vendor/sony/prospero/adb_keys
endif
