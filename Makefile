TARGET := iphone:clang:latest:17.6.1
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LyricAlignment
LyricAlignment_FILES = Tweak.xm
LyricAlignment_FRAMEWORKS = UIKit MediaPlayer AVFoundation
LyricAlignment_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
