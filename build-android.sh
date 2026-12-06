#!/usr/bin/env bash
#
# 使用 Android NDK 交叉编译 ncmdump 原生可执行文件（无需 Termux 环境）。
#
# 用法:
#   ANDROID_NDK_HOME=/path/to/android-ndk ./build-android.sh
#
# 可选环境变量:
#   ANDROID_NDK_HOME / ANDROID_NDK_ROOT / NDK   NDK 路径
#   ABIS        目标 ABI，空格分隔，默认 "arm64-v8a"
#   API         最低 Android API 级别，默认 21 (Android 5.0)
#   TAGLIB_VERSION  使用的 TagLib 版本，默认 2.1.1
#   JOBS        并行编译数，默认取 nproc
#
# 产物: build-android/ncmdump-<abi>
# 该二进制仅依赖 Android 系统自带的 libc/libm/libdl/libz，可直接 adb push 到
# /data/local/tmp 运行。

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${OUT_DIR:-$ROOT/build-android}"
ABIS="${ABIS:-arm64-v8a}"
API="${API:-21}"
TAGLIB_VERSION="${TAGLIB_VERSION:-2.1.1}"
JOBS="${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"

# 查找 NDK
NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-${NDK:-}}}"
if [ -z "$NDK" ]; then
  for candidate in \
      /Application/android-ndk-* \
      "$HOME/Android/Sdk/ndk/"* \
      /opt/android-ndk* \
      /usr/local/android-ndk*; do
    if [ -f "$candidate/build/cmake/android.toolchain.cmake" ]; then
      NDK="$candidate"
      break
    fi
  done
fi
if [ -z "$NDK" ] || [ ! -f "$NDK/build/cmake/android.toolchain.cmake" ]; then
  echo "错误: 未找到 Android NDK，请设置 ANDROID_NDK_HOME 环境变量" >&2
  exit 1
fi
NDK="$(cd "$NDK" && pwd)"
TOOLCHAIN="$NDK/build/cmake/android.toolchain.cmake"

# 根据宿主系统选择 NDK 预编译工具链目录及 strip 工具
case "$(uname -s)" in
  Linux*)  HOST_TAG=linux-x86_64 ;;
  Darwin*) HOST_TAG=darwin-x86_64 ;;
  *)       HOST_TAG=linux-x86_64 ;;
esac
STRIP="$NDK/toolchains/llvm/prebuilt/$HOST_TAG/bin/llvm-strip"

echo "NDK: $NDK"
echo "ABIs: $ABIS (API $API)"
echo "输出: $OUT"
mkdir -p "$OUT"

# 下载并解压 TagLib（只下载一次）
TAGLIB_SRC="$OUT/taglib-src/taglib-$TAGLIB_VERSION"
if [ ! -d "$TAGLIB_SRC" ]; then
  mkdir -p "$OUT/taglib-src"
  TARBALL="$OUT/taglib-src/taglib-$TAGLIB_VERSION.tar.gz"
  if [ ! -f "$TARBALL" ]; then
    echo "下载 TagLib v$TAGLIB_VERSION ..."
    curl -L --fail -o "$TARBALL" \
      "https://github.com/taglib/taglib/releases/download/v$TAGLIB_VERSION/taglib-$TAGLIB_VERSION.tar.gz"
  fi
  tar xzf "$TARBALL" -C "$OUT/taglib-src"
fi

for ABI in $ABIS; do
  echo "==== 构建 $ABI ===="

  TAGLIB_PREFIX="$OUT/taglib/$ABI"
  TAGLIB_BUILD="$OUT/taglib-build/$ABI"

  if [ ! -f "$TAGLIB_PREFIX/lib/libtag.a" ]; then
    echo "-- 配置 TagLib ($ABI)"
    cmake -S "$TAGLIB_SRC" -B "$TAGLIB_BUILD" \
      -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
      -DANDROID_ABI="$ABI" \
      -DANDROID_PLATFORM="android-$API" \
      -DANDROID_STL=c++_static \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$TAGLIB_PREFIX" \
      -DBUILD_SHARED_LIBS=OFF \
      -DBUILD_TESTING=OFF \
      -DBUILD_EXAMPLES=OFF \
      -DBUILD_BINDINGS=OFF

    echo "-- 编译 TagLib ($ABI)"
    cmake --build "$TAGLIB_BUILD" -j"$JOBS"
    cmake --install "$TAGLIB_BUILD"
  fi

  NC_BUILD="$OUT/ncmdump-build/$ABI"
  echo "-- 配置 ncmdump ($ABI)"
  cmake -S "$ROOT" -B "$NC_BUILD" \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DANDROID_ABI="$ABI" \
    -DANDROID_PLATFORM="android-$API" \
    -DANDROID_STL=c++_static \
    -DCMAKE_BUILD_TYPE=Release \
    -DTagLib_DIR="$TAGLIB_PREFIX/lib/cmake/taglib"

  echo "-- 编译 ncmdump ($ABI)"
  cmake --build "$NC_BUILD" -j"$JOBS"

  TARGET="$OUT/ncmdump-$ABI"
  cp "$NC_BUILD/ncmdump" "$TARGET"
  if [ -x "$STRIP" ]; then
    "$STRIP" "$TARGET"
  fi
  chmod 755 "$TARGET"
  echo "-- 产物: $TARGET ($(du -h "$TARGET" | cut -f1))"
done

echo "完成。推送到设备示例："
echo "  adb push $OUT/ncmdump-arm64-v8a /data/local/tmp/ncmdump"
echo "  adb shell chmod 755 /data/local/tmp/ncmdump"
echo "  adb shell /data/local/tmp/ncmdump -h"
