CXX := clang++
CXXFLAGS := -std=c++17 -O3 -Wall -Wextra -Wno-unused-parameter -march=native

HOMEBREW_PREFIX ?= /opt/homebrew
GMP_PREFIX := $(HOMEBREW_PREFIX)/opt/gmp
MPFR_PREFIX := $(HOMEBREW_PREFIX)/opt/mpfr
EIGEN_PREFIX := $(HOMEBREW_PREFIX)/opt/eigen
YYJSON_PREFIX := $(HOMEBREW_PREFIX)/opt/yyjson
GIAC_PREFIX := $(HOMEBREW_PREFIX)/opt/giac

INCLUDES := -isystem $(GMP_PREFIX)/include \
            -isystem $(MPFR_PREFIX)/include \
            -isystem $(EIGEN_PREFIX)/include/eigen3 \
            -isystem $(YYJSON_PREFIX)/include \
            -Isrc

LDFLAGS := -L$(GMP_PREFIX)/lib -Wl,-rpath,$(GMP_PREFIX)/lib \
           -L$(MPFR_PREFIX)/lib -Wl,-rpath,$(MPFR_PREFIX)/lib \
           -L$(YYJSON_PREFIX)/lib -Wl,-rpath,$(YYJSON_PREFIX)/lib

LIBS := -lgmpxx -lgmp -lmpfr -lyyjson

# Optional Giac backend: auto-enable if USE_GIAC=1 or if libgiac is present and USE_GIAC != 0
ifneq ($(wildcard $(GIAC_PREFIX)/include/giac/giac.h),)
  USE_GIAC ?= 1
else
  USE_GIAC ?= 0
endif

ifeq ($(USE_GIAC),1)
  CXXFLAGS += -DUSE_GIAC
  INCLUDES += -I$(GIAC_PREFIX)/include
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
        src/format.cpp \
        src/main.cpp

OBJS := $(SRCS:src/%.cpp=build/%.o)
TARGET := scalar-engine

.PHONY: all clean test

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CXX) $(CXXFLAGS) $(OBJS) -o $(TARGET) $(LDFLAGS) $(LIBS)

build/%.o: src/%.cpp src/*.hpp | build
	$(CXX) $(CXXFLAGS) $(INCLUDES) -c $< -o $@

build:
	mkdir -p build

test: $(TARGET)
	./test_engine.sh

clean:
	rm -rf build $(TARGET)
