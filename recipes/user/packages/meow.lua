local build_meta = require("recipes.user.toolchain.build-meta")

local meow = LunarPackage {
    name = "meow",
    version = "1.0",
    revision = 1,
    source = Source {
        name = "meow",
        Local("dist-src/packages/meow")
    },
    dependencies = {
        "build-essential",
        "make",
    },
    build = [[
        $CC $SOURCE_DIR/meow.c -o $BUILD_DIR/meow
    ]],
    install = [[
    	mkdir -p "$INSTALL_DIR$PREFIX/bin"
        cp $BUILD_DIR/meow "$INSTALL_DIR$PREFIX/bin/meow"
    ]]
}

return meow
