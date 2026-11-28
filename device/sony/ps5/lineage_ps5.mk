# Sony PlayStation 5 (Oberon / GFX1013).
PRODUCT_IS_ATV := true
PRODUCT_CHARACTERISTICS := tv

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base.mk)
$(call inherit-product, device/google/atv/products/atv_system_ext.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/non_ab_device.mk)
$(call inherit-product, vendor/lineage/config/common_full_tv.mk)
$(call inherit-product, device/sony/ps5/device.mk)

PRODUCT_NAME := lineage_ps5
PRODUCT_DEVICE := ps5
PRODUCT_BRAND := Sony
PRODUCT_MODEL := PlayStation 5
PRODUCT_MANUFACTURER := Sony
