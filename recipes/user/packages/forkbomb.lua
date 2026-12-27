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
        "build-essential",
        "make",
    },
    build = [[
        $CC $SOURCE_DIR/forkbomb.c -o $BUILD_DIR/pctest
    ]],
    install = [[
    	mkdir -p "$INSTALL_DIR$PREFIX/bin"
        cp $BUILD_DIR/pctest "$INSTALL_DIR$PREFIX/bin/pctest"
    ]]
}

return forkbomb
