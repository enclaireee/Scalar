CXX := clang++
CC := clang

# Portable CPU target: never use -march=native for shipped binaries (CI runners may have
# newer CPUs than end users). apple-m1 is the baseline for all Apple Silicon Macs.
# Defined before CXXFLAGS because ':=' expands immediately.
ARCH_FLAGS ?= -arch arm64 -mcpu=apple-m1 -mmacosx-version-min=14.0
CXXFLAGS := -std=c++17 -O3 -Wall -Wextra -Wno-unused-parameter $(ARCH_FLAGS)

HOMEBREW_PREFIX ?= /opt/homebrew
GMP_PREFIX := $(HOMEBREW_PREFIX)/opt/gmp
EIGEN_PREFIX := $(HOMEBREW_PREFIX)/opt/eigen
YYJSON_DIR := third_party/yyjson
GIAC_PREFIX := $(HOMEBREW_PREFIX)/opt/giac

INCLUDES := -isystem $(GMP_PREFIX)/include \
            -isystem $(EIGEN_PREFIX)/include/eigen3 \
            -isystem $(YYJSON_DIR) \
            -Isrc

# Link GMP statically so the shipped engine has no Homebrew runtime dependencies.
# yyjson is vendored and compiled from source (Homebrew ships no static archive).
LDFLAGS :=
LIBS := $(GMP_PREFIX)/lib/libgmpxx.a $(GMP_PREFIX)/lib/libgmp.a

# Optional Giac backend: explicit opt-in only (USE_GIAC=1) so builds stay reproducible
# and never silently link Homebrew libgiac into shipped binaries.
USE_GIAC ?= 0

ifeq ($(USE_GIAC),1)
  CXXFLAGS += -DUSE_GIAC
  INCLUDES += -I$(GIAC_PREFIX)/include
  # NOTE: giac is dynamically linked; only enable USE_GIAC for local development builds.
  LDFLAGS += -L$(GIAC_PREFIX)/lib -Wl,-rpath,$(GIAC_PREFIX)/lib
  LIBS += -lgiac
endif

SRCS := src/ast.cpp \
        src/parser.cpp \
        src/simplify.cpp \
        src/poly.cpp \
        src/calculus.cpp \
        src/matrix.cpp \
        src/ee.cpp \
        src/numeric.cpp \
        src/format.cpp \
        src/main.cpp

OBJS := $(SRCS:src/%.cpp=build/%.o) build/yyjson.o
DEPS := $(SRCS:src/%.cpp=build/%.d)
TARGET := scalar-engine

.PHONY: all clean test asan

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CXX) $(CXXFLAGS) $(OBJS) -o $(TARGET) $(LDFLAGS) $(LIBS)

build/%.o: src/%.cpp | build
	$(CXX) $(CXXFLAGS) $(INCLUDES) -MMD -MP -c $< -o $@

-include $(DEPS)

build/yyjson.o: $(YYJSON_DIR)/yyjson.c $(YYJSON_DIR)/yyjson.h | build
	$(CC) -std=c11 -O3 $(ARCH_FLAGS) -c $< -o $@

build:
	mkdir -p build

test: $(TARGET)
	./test_engine.sh

asan:
	$(MAKE) clean
	$(MAKE) CXXFLAGS="-std=c++17 -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer -Wall -Wextra -Wno-unused-parameter $(ARCH_FLAGS)" test
	$(MAKE) clean all

clean:
	rm -rf build $(TARGET)
