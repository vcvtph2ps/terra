local fabricate = require("recipes.system_tools.fabricate")
local clang_tidy_plugin = require("recipes.system_tools.clang-tidy-plugin")
local kernel = require("recipes.system.kernel")

local driver_source = Source {
    name = "driver",
    base = Local("dist-src/drivertest")
}

local driver = Package {
    name = "driver",
    version = "1.0",
    revision = 1,
    source = driver_source,
    dependencies = {
        kernel.headers,
        kernel.kernel,
        fabricate,
        clang_tidy_plugin,

        "nasm", "clang", "clang-tidy", "lld", "llvm", "ninja-build",
        "python3", "zstd", "make", "tree"
    },
    env = {
        ARCH = chariot.target_arch,
    },
    build = [[
        make -C $SOURCE_DIR ARCH=$ARCH BUILD_DIR=$BUILD_DIR SYSROOT_DIR=$SYSROOT_DIR KERNEL_HEADERS_DIR=$SYSROOT_DIR/usr/include
    ]],
    install = [[
        mkdir -p "$INSTALL_DIR$PREFIX/lib/drivers"
        cp $BUILD_DIR/driver.so "$INSTALL_DIR$PREFIX/lib/drivers/driver.so"
    ]]
}

return driver
