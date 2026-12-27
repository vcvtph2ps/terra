local hellocxx = LunarPackage {
    name = "hellocxx",
    version = "1.0",
    revision = 1,
    source = Source {
        name = "hellocxx",
        Local("dist-src/packages/hellocxx")
    },
    dependencies = {
        "build-essential",
        "make",
    },
    build = [[
        $CXX -std=c++23 $SOURCE_DIR/hellocxx.cpp -o $BUILD_DIR/hellocxx
    ]],
    install = [[
    	mkdir -p "$INSTALL_DIR$PREFIX/bin"
        cp $BUILD_DIR/hellocxx "$INSTALL_DIR$PREFIX/bin/hellocxx"
    ]]
}

return hellocxx
