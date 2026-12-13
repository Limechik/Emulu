TARGET := iphone:clang:4.3:4.3
ARCHS := armv7
THEOS_PLATFORM_DEB_COMPRESSION_TYPE ?= gzip

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME := Emulu
NANO := Vendor/NanoJava
Emulu_FILES := $(wildcard App/*.m App/*.c $(NANO)/src/vm/*.c $(NANO)/src/util/*.c $(NANO)/src/midp/*.c $(NANO)/src/audio/*.c)
Emulu_CFLAGS := -fwrapv -Wno-unused-parameter -Wno-missing-field-initializers -Wno-shorten-64-to-32 -I$(NANO)/src
Emulu_OBJCFLAGS := -fno-objc-arc
Emulu_FRAMEWORKS := UIKit Foundation CoreGraphics QuartzCore AudioToolbox AVFoundation
Emulu_RESOURCE_DIRS := Resources
Emulu_RESOURCE_FILES := LICENSE

include $(THEOS_MAKE_PATH)/application.mk
