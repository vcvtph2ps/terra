ARCH               ?=
SOURCE_DIR         ?= src
BUILD_DIR          ?= build
KERNEL_HEADERS_DIR ?=
CC                 := clang
LD                 := ld.lld

CFLAGS := -std=gnu23 -O2 -Wall -Wextra -ffreestanding -fPIC \
          -fvisibility=hidden -fno-common -fno-stack-protector \
          -fno-unwind-tables -fno-asynchronous-unwind-tables -fno-strict-aliasing -I$(KERNEL_HEADERS_DIR)

ifneq ($(filter $(ARCH),x86 x86_64),)
    CFLAGS += --target=x86_64-unknown-elf \
              -mno-red-zone -mgeneral-regs-only
else ifneq ($(filter $(ARCH),riscv riscv64),)
    CFLAGS += --target=riscv64-unknown-elf \
              -march=rv64imac_zicsr_zifencei -mabi=lp64 \
              -mcmodel=medany
else ifeq ($(ARCH),ia64)
    CC := ia64-linux-gnu-gcc
    LD := ia64-linux-gnu-ld
    CFLAGS += -ffixed-r13 -mfixed-range=f16-f127 \
            -minline-int-divide-min-latency
else
    $(error ARCH must be x86_64, riscv64 or ia64, got '$(ARCH)')
endif

LDFLAGS := -shared -Bsymbolic -e driver_main -z max-page-size=4096 -z now -z norelro -z text

SRCS   := $(wildcard $(SOURCE_DIR)/*.c)
OBJS   := $(patsubst $(SOURCE_DIR)/%.c,$(BUILD_DIR)/%.o,$(SRCS))
DEPS   := $(OBJS:.o=.d)
TARGET := $(BUILD_DIR)/driver.so

.PHONY: all clean

all: $(TARGET)

$(TARGET): $(OBJS)
	$(LD) $(LDFLAGS) $^ -o $@

$(BUILD_DIR)/%.o: $(SOURCE_DIR)/%.c Makefile | $(BUILD_DIR)
	$(CC) $(CFLAGS) -MMD -MP -c $< -o $@

$(BUILD_DIR):
	mkdir -p $@

clean:
	rm -rf $(BUILD_DIR)

-include $(DEPS)
