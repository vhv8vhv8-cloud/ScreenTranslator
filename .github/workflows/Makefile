TARGET := iphone:clang:latest:16.0
INSTALL_TARGET_PROCESSES = SpringBoard
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ScreenTranslator

ScreenTranslator_FILES = Tweak.x
ScreenTranslator_CFLAGS = -fobjc-arc
ScreenTranslator_FRAMEWORKS = UIKit Foundation Vision CoreGraphics QuartzCore IOSurface

include $(THEOS_MAKE_PATH)/tweak.mk
