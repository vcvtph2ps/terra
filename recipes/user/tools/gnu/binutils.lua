local autotools = require("recipes.user.tools.autotools")
local reconfigure = require("recipes.user.tools.reconfigure")
local pkgconf = require("recipes.user.tools.pkgconf")

local BINUTILS_VERSION = "2.44"
local binutils_source = Source {
    name = "cross-binutils",
    GnuArchive("binutils", BINUTILS_VERSION, "tar.gz", "0cdd76777a0dfd3dd3a63f215f030208ddb91c2361d2bcc02acec0f1c16b6a2e"),
    patches = { "patches/binutils.patch", "patches/binutils-ia64.patch" },
    dependencies = { pkgconf, reconfigure, autotools.autoconf_2_69, autotools.automake, autotools.libtool, autotools.libtool_source, "perl", "m4" },
    prepare = [[
        reconfigure.sh -I"$(realpath ./config)"
        ls $SOURCES_DIR/libtool/build-aux/{config.sub,config.guess,install-sh}
        cp -pv $SOURCES_DIR/libtool/build-aux/{config.sub,config.guess,install-sh} libiberty/
    ]]
}

local binutils = Tool {
    name = "cross-binutils",
    version = BINUTILS_VERSION,
    revision = 1,
    source = binutils_source,
    dependencies = { "build-essential", "texinfo", pkgconf, autotools.autoconf_2_69, autotools.automake, autotools.libtool },
    env = {
        TARGET = chariot.target_arch
    },
    configure = [[
        $SOURCE_DIR/configure \
            --with-sysroot=$SYSROOT_DIR \
            --prefix=$PREFIX \
            --target=$TARGET-lunar \
            --enable-targets=$TARGET-elf \
            --disable-nls \
            --enable-default-execstack=no \
            --disable-werror
    ]],
    build = [[
        PATH="$PATH:/usr/bin/core_perl" make -j$PARALLELISM
    ]],
    install = [[
        DESTDIR=$INSTALL_DIR make install-strip
    ]]
}

return binutils
