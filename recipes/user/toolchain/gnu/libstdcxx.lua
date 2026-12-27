local gcc = require("recipes.user.tools.gnu.gcc")
local mlibc = require("recipes.user.toolchain.mlibc")
local gcc_source = require("recipes.user.sources.gcc")

local libstdcxx = Package {
    name = "libstdcxx",
    version = gcc_source.GCC_VERSION,
    revision = 1,
    dependencies = {
        gcc,
    },
    runtime_dependencies = {
        mlibc,
    },
    env = {
        TARGET_ARCH = chariot.target_arch
    },
    install = [[
        mkdir -p $INSTALL_DIR$PREFIX/lib
        cp -L "$($TARGET_ARCH-lunar-gcc -print-file-name=libstdc++.so.6)" $INSTALL_DIR$PREFIX/lib/libstdc++.so.6
    ]],
}

return libstdcxx
