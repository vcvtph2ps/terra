local BINUTILS_VERSION = "2.44"
local autotools = require("recipes.user.tools.autotools")
local reconfigure = require("recipes.user.tools.reconfigure")
local pkgconf = require("recipes.user.tools.pkgconf")
local build_meta = require("recipes.user.toolchain.build-meta")


local binutils_source = Source {
    name = "binutils",
    GnuArchive("binutils", BINUTILS_VERSION, "tar.gz", "0cdd76777a0dfd3dd3a63f215f030208ddb91c2361d2bcc02acec0f1c16b6a2e"),
    patches = {
        "patches/binutils.patch",
        "patches/binutils-ld-defaults.patch",
    },
    dependencies = { "perl", "m4", pkgconf, reconfigure, autotools.autoconf_2_69, autotools.automake, autotools.libtool, autotools.libtool_source },
    prepare = [[
        reconfigure.sh -I"$(realpath ./config)"
        ls $SOURCES_DIR/libtool/build-aux/{config.sub,config.guess,install-sh}
        cp -pv $SOURCES_DIR/libtool/build-aux/{config.sub,config.guess,install-sh} libiberty/
    ]]
}

local binutils = LunarPackage {
    name = "binutils",
    version = BINUTILS_VERSION,
    revision = 1,
    source = binutils_source,
    dependencies = {
        "build-essential",
        "texinfo",
        pkgconf,
        autotools.autoconf_2_69,
        autotools.automake,
        autotools.libtool,
    },
    configure = [[
        CFLAGS="-g -O2 -std=gnu17" \
        CXXFLAGS="-g -O2 -std=gnu++17" \
        $SOURCE_DIR/configure \
            --with-sysroot=/ \
            --with-lib-path=/usr/local/lib:/lib:/usr/lib \
            --prefix=$PREFIX \
            --host=$TARGET_ARCH-lunar \
            --target=$TARGET_ARCH-lunar \
            --enable-targets=$TARGET_ARCH-elf,$TARGET_ARCH-pe \
            --disable-nls \
            --enable-default-execstack=no \
            --disable-werror
    ]],
    build = [[
        PATH="$PATH:/usr/bin/core_perl" make
    ]],
    install = [[
        DESTDIR=$INSTALL_DIR make install-strip
    ]]
}

return binutils
