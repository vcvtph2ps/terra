local autotools = require("recipes.user.tools.autotools")
local reconfigure = require("recipes.user.tools.reconfigure")
local pkgconf = require("recipes.user.tools.pkgconf")
local mlibc_headers = require("recipes.user.toolchain.mlibc_headers")
local mlibc = require("recipes.user.toolchain.mlibc")
local binutils = require("recipes.user.tools.gnu.binutils")
local gcc_source = require("recipes.user.sources.gcc")

local gcc = Tool {
    name = "cross-gcc",
    version = gcc_source.GCC_VERSION,
    revision = 1,
    source = gcc_source.gcc,
    dependencies = {
        "build-essential",
        "texinfo",
        "m4",
        "perl",
        binutils,

        pkgconf,
        reconfigure,
        autotools.autoconf_2_69,
        autotools.automake,
        autotools.libtool,
        autotools.autoconf_archive,
        autotools.libtool_source,

        mlibc_headers,
        mlibc
    },
    runtime_dependencies = {
        binutils,
    },
    env = {
        TARGET = chariot.target_arch
    },
    configure = [[
        cp -a "$SOURCE_DIR" "$BUILD_DIR/gcc-src"

        CFLAGS="-O2" CXXFLAGS="-O2 -fno-char8_t" $BUILD_DIR/gcc-src/configure \
            --target=$TARGET-lunar \
            --prefix=$PREFIX \
            --with-sysroot=$SYSROOT_DIR \
            --enable-languages=c,c++ \
            --disable-nls \
            --disable-multilib \
            --enable-initfini-array \
            --enable-threads=posix \
            --enable-shared \
            --enable-host-shared
    ]],
    build = [[
         export PATH="$PATH:/usr/bin/core_perl"
         make -j$PARALLELISM all-gcc
         make -j$PARALLELISM all-target-libgcc
         make -j$PARALLELISM all-target-libstdc++-v3
    ]],
    install = [[
        DESTDIR=$INSTALL_DIR make install-gcc
        DESTDIR=$INSTALL_DIR make install-target-libgcc
        DESTDIR=$INSTALL_DIR make install-target-libstdc++-v3
    ]],
}

return gcc
