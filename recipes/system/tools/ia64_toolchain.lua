local BINUTILS_VERSION = "2.44"
local GMP_VERSION = "6.2.1"
local MPFR_VERSION = "4.1.0"
local MPC_VERSION = "1.2.1"
local GCC_VERSION = "15.2.0"

local binutils_source = Source {
    name = "ia64-binutils",
    GnuArchive("binutils", BINUTILS_VERSION, "tar.gz",
        "0cdd76777a0dfd3dd3a63f215f030208ddb91c2361d2bcc02acec0f1c16b6a2e"),
}

local gmp_source = Source {
    name = "ia64-gmp",
    GnuArchive("gmp", GMP_VERSION, "tar.bz2",
        "eae9326beb4158c386e39a356818031bd28f3124cf915f8c5b1dc4c7a36b4d7c"),
}

local mpfr_source = Source {
    name = "ia64-mpfr",
    GnuArchive("mpfr", MPFR_VERSION, "tar.bz2",
        "feced2d430dd5a97805fa289fed3fc8ff2b094c02d05287fd6133e7f1f0ec926"),
}

local mpc_source = Source {
    name = "ia64-mpc",
    GnuArchive("mpc", MPC_VERSION, "tar.gz",
        "17503d2c395dfcf106b622dc142683c1199431d095367c6aacba6eec30340459"),
}

local gcc_source = Source {
    name = "ia64-gcc",
    GnuArchive("gcc", GCC_VERSION, "tar.gz",
        "7294d65cc1a0558cb815af0ca8c7763d86f7a31199794ede3f630c0d1b0a5723"),
    dependencies = {
        "perl", "m4", "build-essential", "texinfo",
        gmp_source,
        mpfr_source,
        mpc_source,
    },
    prepare = [[
        cp -a "$SOURCES_DIR/ia64-gmp"  ./gmp
        cp -a "$SOURCES_DIR/ia64-mpfr" ./mpfr
        cp -a "$SOURCES_DIR/ia64-mpc"  ./mpc
        rm -rf gettext*
    ]],
}

local ia64_toolchain = Tool {
    name = "ia64-toolchain",
    version = GCC_VERSION,
    revision = 1,
    source = gcc_source,
    dependencies = {
        "build-essential",
        "texinfo",
        "m4",
        "perl",
        "gawk",
        "bison",
        "flex",
        "gperf",
        "file",

        binutils_source,
    },
    configure = [[
        cd "$BUILD_DIR"

        mkdir -p "$BUILD_DIR/binutils"
        ( cd "$BUILD_DIR/binutils" && "$SOURCES_DIR/ia64-binutils/configure" \
            --target=ia64-linux-gnu \
            --prefix="$PREFIX" \
            --disable-nls \
            --disable-multilib \
            --disable-werror )

        CFLAGS="-O2" CXXFLAGS="-O2 -fno-char8_t" "$SOURCE_DIR/configure" \
            --target=ia64-linux-gnu \
            --prefix="$PREFIX" \
            --enable-languages=c \
            --without-headers \
            --disable-bootstrap \
            --disable-multilib \
            --disable-nls \
            --disable-shared \
            --disable-libssp \
            --disable-libquadmath \
            --disable-libgomp \
            --disable-libatomic \
            --disable-libvtv \
            --disable-libsanitizer \
            --disable-threads \
            --disable-decimal-float \
            --disable-fixed-point
    ]],
    build = [[
        cd "$BUILD_DIR"
        export PATH="$PATH:/usr/bin/core_perl"

        make -C binutils -j"$PARALLELISM"

        make -C binutils install DESTDIR="$BUILD_DIR/binstage"
        export PATH="$BUILD_DIR/binstage$PREFIX/bin:$PATH"

        make -j"$PARALLELISM" all-gcc
        make -j"$PARALLELISM" all-target-libgcc
    ]],
    install = [[
        cd "$BUILD_DIR"

        make -C binutils install DESTDIR="$INSTALL_DIR"
        export PATH="$INSTALL_DIR$PREFIX/bin:$PATH"

        make install-gcc DESTDIR="$INSTALL_DIR"
        make install-target-libgcc DESTDIR="$INSTALL_DIR"
    ]],
}

return ia64_toolchain
