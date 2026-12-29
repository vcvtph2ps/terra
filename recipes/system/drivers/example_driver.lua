local driver_source = Source {
    name = "driver",
    base = Local("dist-src/example-driver")
}

local driver = LunarDriver {
    name = "driver",
    version = "1.0",
    revision = 1,
    source = driver_source,
    dependencies = {
        "make"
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
