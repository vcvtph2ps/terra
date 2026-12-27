local mkimg = Tool {
    name = "mkimg",
    version = "1.0",
    revision = 1,
    source = Source {
        "mkimg",
        Git("https://github.com/elysium-os/mkimg.git", "ef9aace290a4c21bba10be324059031ff6136d70"),
        dependencies = {
            "golang"
        },
        prepare = [[
            go mod vendor
        ]]
    },
    dependencies = {
        "golang"
    },
    build = [[
        go build -C $SOURCE_DIR -o $BUILD_DIR
    ]],
    install = [[
        install -D mkimg $INSTALL_DIR$PREFIX/bin/mkimg
    ]]
}

return mkimg
