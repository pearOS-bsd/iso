#!/bin/sh
# SPDX-License-Identifier: BSD-2-Clause
# The runtime libraries of pearOS that take the place of the dyld cache's copies: libobjc (objc4), libdispatch, libc++, libc++abi and libunwind (LLVM), built on FreeBSD
# with no file of Apple's; and libxpc (pearOS-bsd/libxpc).
#   sh tools/runtime-libs.sh DYLDREPO HDRS OUT LIBOBJC LIBDISPATCH LIBCXX LIBSYSTEM WORK LIBXPC
#   HDRS: the work directory of dyld/tools/sdk/build-dyld.sh;  OUT: gets the six dylibs, flat (pearos.conf wsbsd_runtime puts it in DYLD_LIBRARY_PATH), and libxpc.dylib in OUT/xpc (a switch of its own, wsbsd_libxpc);
#   LIBCXX needs llvm-project sources of the compiler's release (LLVM_DIR, else fetched into WORK) and a libSystem.B to link against (built from LIBSYSTEM, not installed)
set -e
[ $# = 9 ] || { sed -n 5,7p "$0"; exit 1; }
D=$1; W=$2; OUT=$3; OBJC=$4; DISP=$5; CXXR=$6; SYS=$7; XPC=$9; B=$8/runtime
rm -rf "$B"; mkdir -p "$B" "$OUT/xpc"
sh "$OBJC/tools/build.sh" "$D" "$W" "$B/objc"
sh "$DISP/tools/build.sh" "$W" "$B/dispatch"
sh "$SYS/tools/build.sh" "$D" "$W" "$B/root"
LLVM=${LLVM_DIR:-$8/llvm-project}
if [ ! -d "$LLVM/libcxxabi" ]; then
	v=$(${CC:-/usr/local/llvm21/bin/clang} -dumpversion)
	rm -rf "$LLVM"; git clone -q --depth 1 --filter=blob:none --sparse -b "llvmorg-$v" https://github.com/llvm/llvm-project "$LLVM"
	git -C "$LLVM" sparse-checkout set libcxx/include libcxx/src libcxxabi/include libcxxabi/src libunwind/include libunwind/src libc compiler-rt/include compiler-rt/lib/builtins
fi
# libc++ takes __divti3 and friends from libcompiler_rt (on a Mac through libSystem's re-export): the linker is given that library too, and libc++ binds to it directly
sh "$SYS/tools/compiler-rt.sh" "$LLVM" "$B/root" "$W"
printf '#!/bin/sh\nexec %s "$@" %s\n' "${LD64:-/usr/local/llvm21/bin/ld64.lld}" "$B/root/usr/lib/system/libcompiler_rt.dylib" > "$B/ld64"; chmod +x "$B/ld64"
LD64="$B/ld64" sh "$CXXR/tools/build.sh" "$LLVM" "$W" "$B/root"
cp "$B/objc/usr/lib/libobjc.A.dylib" "$B/objc/usr/lib/libobjc-trampolines.dylib" "$B/dispatch/usr/lib/system/libdispatch.dylib" \
	"$B/root/usr/lib/libc++.1.dylib" "$B/root/usr/lib/libc++abi.dylib" "$B/root/usr/lib/system/libunwind.dylib" "$OUT/"
sh "$XPC/tools/build.sh" "$B/xpc" "$W"
cp "$B/xpc/libxpc.dylib" "$OUT/xpc/"
