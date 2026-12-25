#!/bin/bash
# 在自己的 Apple 芯片 Mac 上编译 HiDesk。
#   build-mac.sh         编译 Apple 芯片版，源码在 ~/HiDesk-build/src
#   build-mac.sh intel   编译 Intel 版，源码在 ~/HiDesk-build/intel/src
# Intel 版在 Rosetta 里编译：各种编译脚本会以为自己就在 Intel Mac 上，不需要交叉编译。
# 工具、缓存和成品都放在 ~/HiDesk-build；另外只会用 Homebrew 补装缺少的小工具。
# 不需要管理员密码。中断后重新运行会接着做。
set -euo pipefail

VERSION=1.5.5
FLUTTER_VERSION=3.44.9
RUST_VERSION=1.81
VCPKG_COMMIT=9e593bb18ea69cc5095e012465dcd675a822ed0d

SRC="$(cd "$(dirname "$0")/.." && pwd)"
BASE="$HOME/HiDesk-build"
TARGET="${1:-apple}"
case "$TARGET" in
  apple)
    ROOT="$BASE" ARCH=arm64 NAME=aarch64 MIN_MACOS=12.3 TRIPLET=arm64-osx
    RUST_HOST=aarch64-apple-darwin EXTRA=--screencapturekit RUN=()
    ;;
  intel)
    ROOT="$BASE/intel" ARCH=x86_64 NAME=x86_64 MIN_MACOS=10.15 TRIPLET=x64-osx
    RUST_HOST=x86_64-apple-darwin EXTRA= RUN=(arch -x86_64)
    ;;
  *) echo "用法：build-mac.sh [intel]"; exit 1 ;;
esac
LOG="$ROOT/build.log"
OUT="$ROOT/HiDesk-$VERSION-$NAME.dmg"
say() { printf '\n\033[1;32m== %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31m停止：%s\033[0m\n' "$*"; exit 1; }

[ "$SRC" = "$ROOT/src" ] || die "请把源码放在 $ROOT/src 后再运行。"

if [ -z "${HIDESK_LOGGING:-}" ]; then
  # 编译期间不休眠，并保存日志。
  export HIDESK_LOGGING=1
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" != 1 ]; then die "这台不是 Apple 芯片的 Mac。"; fi
  if [ "$TARGET" = intel ] && ! arch -x86_64 /usr/bin/true 2>/dev/null; then
    die "需要先安装 Rosetta，请运行：softwareupdate --install-rosetta"
  fi
  set +e
  caffeinate -i ${RUN[@]+"${RUN[@]}"} /bin/bash "$0" "$@" 2>&1 | tee "$LOG"
  code=${PIPESTATUS[0]}
  if [ "$code" -ne 0 ]; then
    printf '\n\033[1;31m编译没有完成。请告诉 Claude，日志在：%s\033[0m\n' "$LOG"
  fi
  exit "$code"
fi

say "1/7 检查电脑"
date
sw_vers
[ "$(uname -m)" = "$ARCH" ] || die "运行方式不对：现在是 $(uname -m)，需要 $ARCH。"
echo "编译目标：$NAME"
XCODE=/Applications/Xcode.app/Contents/Developer
[ -d "$XCODE" ] || die "没有找到 Xcode。"
export DEVELOPER_DIR="$XCODE"
xcodebuild -version || die "Xcode 还不能用，请先打开一次 Xcode，按提示完成安装。"
xcodebuild -license check >/dev/null 2>&1 || die "请先打开一次 Xcode，同意许可协议，再重新运行。"
xcrun --sdk macosx --show-sdk-version
FREE_GB=$(df -g "$HOME" | awk 'NR==2 {print $4}')
echo "硬盘可用：${FREE_GB} GB"
if [ ! -d "$ROOT/vcpkg/installed" ] && [ "$FREE_GB" -lt 35 ]; then
  die "硬盘可用空间不足 35 GB，请先清理。"
fi
BREW=/opt/homebrew/bin/brew
[ -x "$BREW" ] || die "没有找到 Homebrew。"
# Homebrew 和 Flutter 始终以 Apple 芯片方式运行。
brew_() { arch -arm64 "$BREW" "$@"; }
flutter_() { arch -arm64 "$BASE/flutter/bin/flutter" "$@"; }

say "2/7 补装缺少的小工具"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_UPGRADE=1 HOMEBREW_NO_INSTALL_CLEANUP=1
install_tool() {
  local try
  for try in 1 2 3; do
    if brew_ list --formula "$1" >/dev/null 2>&1; then echo "已有 $1"; return 0; fi
    brew_ install "$1" && return 0
    # Homebrew 更新证书组件时偶尔会关联冲突，重新关联后再试。
    echo "安装 $1 没有成功，修复关联后重试（第 $try 次）"
    brew_ unlink ca-certificates || true
    brew_ link --overwrite ca-certificates || true
  done
  brew_ list --formula "$1" >/dev/null 2>&1 || die "Homebrew 装不上 $1。"
}
for f in llvm pkgconf cmake ninja nasm autoconf automake libtool gnu-sed cocoapods; do
  install_tool "$f"
done
arch -arm64 /opt/homebrew/bin/pod --version || die "CocoaPods 还不能用。"
GSED="$(brew_ --prefix gnu-sed)/libexec/gnubin"

# 全部使用独立目录，不影响电脑上已有的 Rust、Flutter 设置。
export RUSTUP_HOME="$ROOT/rustup" CARGO_HOME="$ROOT/cargo" PUB_CACHE="$BASE/pub-cache"
export VCPKG_ROOT="$ROOT/vcpkg" VCPKG_DEFAULT_BINARY_CACHE="$ROOT/vcpkg-cache"
export VCPKG_DISABLE_METRICS=1 FLUTTER_SUPPRESS_ANALYTICS=true
export FLUTTER_SWIFT_PACKAGE_MANAGER=false
export MACOSX_DEPLOYMENT_TARGET="$MIN_MACOS"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
export PATH="$CARGO_HOME/bin:$ROOT/tools:$BASE/flutter/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
unset VCPKG_INSTALLED_ROOT CARGO_TARGET_DIR RUSTFLAGS CFLAGS CXXFLAGS LDFLAGS CPATH LIBRARY_PATH SDKROOT || true
mkdir -p "$VCPKG_DEFAULT_BINARY_CACHE" "$ROOT/tools"
# bindgen 要加载和编译进程同一种架构的 libclang，Xcode 自带的只有 Apple 芯片版。
export LIBCLANG_PATH="$XCODE/Toolchains/XcodeDefault.xctoolchain/usr/lib"
if [ "$TARGET" = intel ] && [ ! -x "$ROOT/tools/nasm" ]; then
  # Intel 的汇编代码需要 NASM 2.x，Homebrew 的 3.x 不兼容。
  curl -fL --retry 3 -o "$ROOT/tools/nasm.zip" https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/macosx/nasm-2.16.03-macosx.zip
  echo "0d29bcd8a5fc617333f4549c7c1f93d1866a4a0915c40359e0a8585bb1a5aa75  $ROOT/tools/nasm.zip" | shasum -a 256 -c - || die "NASM 下载不完整。"
  unzip -oqj "$ROOT/tools/nasm.zip" nasm-2.16.03/nasm -d "$ROOT/tools"
  chmod +x "$ROOT/tools/nasm"
fi
[ "$TARGET" != intel ] || nasm --version
if [ "$TARGET" = intel ]; then
  LIBCLANG_DIR="$ROOT/tools/libclang"
  if [ ! -f "$LIBCLANG_DIR/libclang.dylib" ]; then
    curl -fL --retry 3 -o "$ROOT/tools/libclang.zip" https://files.pythonhosted.org/packages/e2/e5/fc61bbded91a8830ccce94c5294ecd6e88e496cc85f6704bf350c0634b70/libclang-18.1.1-py2.py3-none-macosx_10_9_x86_64.whl
    echo "6f14c3f194704e5d09769108f03185fce7acaf1d1ae4bbb2f30a72c2400cb7c5  $ROOT/tools/libclang.zip" | shasum -a 256 -c - || die "libclang 下载不完整。"
    mkdir -p "$LIBCLANG_DIR"
    unzip -oqj "$ROOT/tools/libclang.zip" '*/libclang.dylib' -d "$LIBCLANG_DIR"
  fi
  lipo "$LIBCLANG_DIR/libclang.dylib" -verify_arch x86_64 || die "libclang 架构不对。"
  export LIBCLANG_PATH="$LIBCLANG_DIR"
fi

say "3/7 准备 Rust"
if [ ! -x "$CARGO_HOME/bin/rustup" ]; then
  curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs |
    RUSTUP_INIT_SKIP_PATH_CHECK=yes sh -s -- -y --no-modify-path --profile minimal --default-host "$RUST_HOST" --default-toolchain none
fi
rustup toolchain install "$RUST_VERSION-$RUST_HOST" --profile minimal --component rustfmt --force-non-host
# 用环境变量指定，不用 `rustup default`：它不接受和电脑芯片不同的工具链。
export RUSTUP_TOOLCHAIN="$RUST_VERSION-$RUST_HOST"
rustc -vV

say "4/7 准备 Flutter"
if [ "$(cat "$BASE/flutter/.hidesk" 2>/dev/null)" != "$FLUTTER_VERSION" ]; then
  [ ! -e "$BASE/flutter" ] || mv "$BASE/flutter" "$BASE/flutter-old-$(date +%s)"
  curl -fL --retry 3 -o "$BASE/flutter.zip" \
    "https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/flutter_macos_arm64_$FLUTTER_VERSION-stable.zip"
  unzip -q "$BASE/flutter.zip" -d "$BASE"
  # https://github.com/flutter/flutter/issues/133533
  "$GSED/sed" -i 's/_setFramesEnabledState(false);/\/\/_setFramesEnabledState(false);/g' \
    "$BASE/flutter/packages/flutter/lib/src/scheduler/binding.dart"
  echo "$FLUTTER_VERSION" > "$BASE/flutter/.hidesk"
fi
flutter_ --version

say "5/7 编译音视频组件（很慢，只有第一次需要）"
if [ ! -d "$VCPKG_ROOT/.git" ]; then
  git clone --filter=blob:none https://github.com/microsoft/vcpkg "$VCPKG_ROOT"
fi
git -C "$VCPKG_ROOT" checkout -q "$VCPKG_COMMIT"
[ -x "$VCPKG_ROOT/vcpkg" ] || "$VCPKG_ROOT/bootstrap-vcpkg.sh" -disableMetrics
cd "$SRC"
# 还原上次运行时的临时修改；编译缓存会保留。
git reset -q --hard
"$VCPKG_ROOT/vcpkg" install --triplet "$TRIPLET" --host-triplet "$TRIPLET" --x-install-root="$VCPKG_ROOT/installed"

say "6/7 编译 HiDesk"
PATH="$GSED:$PATH" bash .github/patches/apply_flutter_3.44_source_patches.sh
"$GSED/sed" -i "s/MACOSX_DEPLOYMENT_TARGET=[0-9]*\.[0-9]*/MACOSX_DEPLOYMENT_TARGET=$MIN_MACOS/" build.py
"$GSED/sed" -i "s/platform :osx, '.*'/platform :osx, '$MIN_MACOS'/" flutter/macos/Podfile
"$GSED/sed" -i "s/osx_minimum_system_version = \"[0-9]*\.[0-9]*\"/osx_minimum_system_version = \"$MIN_MACOS\"/" Cargo.toml
"$GSED/sed" -i "s/MACOSX_DEPLOYMENT_TARGET = [0-9]*\.[0-9]*;/MACOSX_DEPLOYMENT_TARGET = $MIN_MACOS;/" flutter/macos/Runner.xcodeproj/project.pbxproj
(cd flutter && flutter_ pub get --enforce-lockfile)
FEATURES="$(python3 ./build.py --flutter --hwcodec --unix-file-copy-paste $EXTRA --print-features | tail -n 1)"
echo "功能：$FEATURES"
cargo build --locked --features "$FEATURES" --release
cp target/release/liblibrustdesk.dylib target/release/librustdesk.dylib
(cd flutter && FLUTTER_XCODE_ARCHS="$ARCH" FLUTTER_XCODE_ONLY_ACTIVE_ARCH=NO flutter_ build macos --release)
cp -f target/release/service flutter/build/macos/Build/Products/Release/HiDesk.app/Contents/MacOS/

say "7/7 签名并生成安装包"
APP="$SRC/flutter/build/macos/Build/Products/Release/HiDesk.app"
[ -x "$APP/Contents/MacOS/service" ] || die "成品不完整。"
find "$APP/Contents/MacOS" "$APP/Contents/Frameworks" -type f | while read -r f; do
  if file -b "$f" | grep -q Mach-O; then
    lipo "$f" -verify_arch "$ARCH" || { echo "架构不对：$f"; exit 1; }
  fi
done || die "有文件不是 $ARCH 版本。"
codesign --force --deep --sign - "$APP"
codesign --force --sign - "$APP/Contents/MacOS/service"
codesign --force --sign - --entitlements flutter/macos/Runner/Release.entitlements "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
plutil -p "$APP/Contents/Info.plist" | grep -E 'CFBundle(Identifier|Name|Executable)'
STAGE="$(mktemp -d)"
ditto "$APP" "$STAGE/HiDesk.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname HiDesk -srcfolder "$STAGE" -format UDZO -ov "$OUT"
shasum -a 256 "$OUT"
# 收起编译原件，避免"应用程序"搜索里出现两个 HiDesk。
touch "$ROOT/.metadata_never_index"
rm -rf "$APP.built"
mv "$APP" "$APP.built"
date
say "完成！安装包：$OUT"
open -R "$OUT" || true
