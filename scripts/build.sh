#!/usr/bin/env bash
set -Eeuxo pipefail

SOLVER=$1
ARCH=$2

BIN=$(pwd)/bin
mkdir -p $BIN

case "$RUNNER_OS" in
  Linux)
    EXECUTABLE_EXT=""
    ;;
  macOS)
    EXECUTABLE_EXT=""
    ;;
  Windows)
    EXECUTABLE_EXT=".exe"
esac

case "$ARCH" in
  arm64)
    ARCH_OPT="--arm64=true"
    ;;
  *)
    ARCH_OPT=""
    ;;
esac

pushd repos/$SOLVER

# Apply Z3 source code fixes
if [[ "$SOLVER" == "z3-4.12.1" ]]; then
    # Fix typo in column_info.h
    COLUMN_INFO_FILE="src/math/lp/column_info.h"
    if [[ -f "$COLUMN_INFO_FILE" ]]; then
        echo "Fixing typo in $COLUMN_INFO_FILE"
        sed -i.bak 's/c\.m_low_bound/c.m_lower_bound/g' "$COLUMN_INFO_FILE"
    fi
    
    # Fix typo in static_matrix.h
    STATIC_MATRIX_FILE="src/math/lp/static_matrix.h"
    if [[ -f "$STATIC_MATRIX_FILE" ]]; then
        echo "Fixing typo in $STATIC_MATRIX_FILE"
        sed -i.bak 's/v\.m_matrix\.get(/v.m_matrix.get_elem(/g' "$STATIC_MATRIX_FILE"
    fi
    
    # Fix typo in static_matrix_def.h
    STATIC_MATRIX_DEF_FILE="src/math/lp/static_matrix_def.h"
    if [[ -f "$STATIC_MATRIX_DEF_FILE" ]]; then
        echo "Fixing typo in $STATIC_MATRIX_DEF_FILE"
        sed -i.bak 's/A\.get_value_of_column_cell(col)/A.get_val(col)/g' "$STATIC_MATRIX_DEF_FILE"
    fi
    
    # Fix tail_matrix.h debug-only get_elem issue
    TAIL_MATRIX_FILE="src/math/lp/tail_matrix.h"
    if [[ -f "$TAIL_MATRIX_FILE" ]]; then
        echo "Fixing debug-only get_elem issue in $TAIL_MATRIX_FILE"
        # Wrap the ref_row struct and operator[] in debug condition
        sed -i.bak 's/struct ref_row {/#ifdef Z3DEBUG\n    struct ref_row {/' "$TAIL_MATRIX_FILE"
        sed -i.bak 's/ref_row operator\[\](unsigned i) const { return ref_row(\*this, i);}/ref_row operator[](unsigned i) const { return ref_row(*this, i);}\n#endif/' "$TAIL_MATRIX_FILE"
    fi
fi

if [[ "$SOLVER" == "z3-4.12.6" ]]; then
    # Fix typo in column_info.h
    COLUMN_INFO_FILE="src/math/lp/column_info.h"
    if [[ -f "$COLUMN_INFO_FILE" ]]; then
        echo "Fixing typo in $COLUMN_INFO_FILE"
        sed -i.bak 's/c\.m_low_bound/c.m_lower_bound/g' "$COLUMN_INFO_FILE"
    fi
    
    # Fix typo in static_matrix.h
    STATIC_MATRIX_FILE="src/math/lp/static_matrix.h"
    if [[ -f "$STATIC_MATRIX_FILE" ]]; then
        echo "Fixing typo in $STATIC_MATRIX_FILE"
        sed -i.bak 's/v\.m_matrix\.get(/v.m_matrix.get_elem(/g' "$STATIC_MATRIX_FILE"
    fi
    
    # Fix typo in static_matrix_def.h
    STATIC_MATRIX_DEF_FILE="src/math/lp/static_matrix_def.h"
    if [[ -f "$STATIC_MATRIX_DEF_FILE" ]]; then
        echo "Fixing typo in $STATIC_MATRIX_DEF_FILE"
        sed -i.bak 's/A\.get_value_of_column_cell(col)/A.get_val(col)/g' "$STATIC_MATRIX_DEF_FILE"
    fi
fi

# Use cmake for Z3 5.3.0 and later, which have no mk_make.py, and for ARM64
# Windows (mk_make.py --arm64 is Darwin-only)
if [[ ! -f scripts/mk_make.py || ( "$RUNNER_OS" == 'Windows' && "$ARCH" == 'arm64' ) ]] ; then
  CMAKE_ARGS=(-G Ninja
    -DCMAKE_BUILD_TYPE=Release
    -DZ3_BUILD_LIBZ3_SHARED=OFF
    -DZ3_USE_LIB_GMP=OFF
    -DZ3_BUILD_DOTNET_BINDINGS=OFF
    -DZ3_BUILD_JAVA_BINDINGS=OFF
    -DZ3_BUILD_PYTHON_BINDINGS=OFF
    -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded)
  if [[ "$RUNNER_OS" == 'Linux' ]] ; then
    # Ubuntu's GCC hardens by default; the GCC of manylinux_2_28 does not
    CMAKE_ARGS+=("-DCMAKE_CXX_FLAGS=-fPIE -D_FORTIFY_SOURCE=2 -fstack-protector-strong -fstack-clash-protection -fcf-protection"
      "-DCMAKE_EXE_LINKER_FLAGS=-pie -Wl,-z,relro,-z,now")
  fi
  if [[ "$RUNNER_OS" == 'Windows' && "$ARCH" != 'arm64' ]] ; then
    # MinGW: link statically, as STATIC_BIN=True does for mk_make.py below,
    # and run the code generators with MinGW's python: MSYS2's own python
    # cannot open the Windows paths that cmake passes them
    CMAKE_ARGS+=(-DCMAKE_EXE_LINKER_FLAGS=-static
      "-DPython3_EXECUTABLE=$(cygpath -m "$MINGW_PREFIX/bin/python.exe")")
  fi
  cmake -S . -B build "${CMAKE_ARGS[@]}"
  cmake --build build --target shell --parallel 4
else
  PYTHON=python
  if [[ "$RUNNER_OS" == 'Windows' ]] ; then
    sed -i.bak -e 's/STATIC_BIN=False/STATIC_BIN=True/' scripts/mk_util.py
    # MSYS2's own python: with MinGW's, mk_make.py would write a Makefile for MSVC
    PYTHON=/usr/bin/python
  fi
  $PYTHON scripts/mk_make.py $ARCH_OPT
  make -C build -j4
fi

cp build/z3$EXECUTABLE_EXT $BIN/$SOLVER$EXECUTABLE_EXT
if [[ "$RUNNER_OS" != 'Windows' || "$ARCH" != 'arm64' ]] ; then
  strip $BIN/$SOLVER$EXECUTABLE_EXT
fi

if [[ "$RUNNER_OS" == 'macOS' ]] ; then
  lipo $BIN/$SOLVER -verify_arch ${ARCH/x64/x86_64}
fi

$BIN/$SOLVER$EXECUTABLE_EXT --version

popd
