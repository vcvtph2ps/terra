local build_meta = require("recipes.user.toolchain.build-meta")

local forkbomb = LunarPackage {
    name = "forkbomb",
    version = "1.0",
    revision = 1,
    source = Source {
        name = "forkbomb",
        Local("dist-src/packages/forkbomb")
    },
    dependencies = {
        build_meta.cc,
        build_meta.libc_headers,
        build_meta.libc,

        "build-essential",
        "make",
    },
    build = [[
        lunar-clang $SOURCE_DIR/forkbomb.c -o $BUILD_DIR/pctest
    ]],
    install = [[
    	mkdir -p "$INSTALL_DIR$PREFIX/bin"
        cp $BUILD_DIR/pctest "$INSTALL_DIR$PREFIX/bin/pctest"
    ]]
}

return forkbomb
