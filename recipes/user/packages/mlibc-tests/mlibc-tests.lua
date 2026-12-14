local build_meta = require("recipes.user.toolchain.build-meta")
local mlibc_source = require("recipes.user.sources.mlibc")
local runsh = chariot.read_file("recipes/user/packages/mlibc-tests/run.sh")

local mlibc_tests = LunarPackage {
    name = "mlibc_tests",
    version = "1.0",
    revision = 1,
    source = mlibc_source,
    dependencies = {
        build_meta.cc,
        build_meta.libc_headers,
        build_meta.libc,

        "build-essential",
        "make",
    },
    env = {
        TARGET_ARCH = chariot.target_arch,
    },
    build = [[
        for suite in posix ansi; do
            mkdir -p "$BUILD_DIR/$suite"
              for src in $SOURCE_DIR/tests/$suite/*.c; do
                    name=$(basename "$src" .c)
                    lunar-clang -D_GNU_SOURCE=1 "$src" -o "$BUILD_DIR/$suite/$name"
              done
        done

        # While we do not support linux only apis, epoll shim covers timerfd and ppoll, so we might as well test them
        mkdir -p "$BUILD_DIR/linux"
        for src in $SOURCE_DIR/tests/linux/ppoll.c $SOURCE_DIR/tests/linux/timerfd.c; do
              name=$(basename "$src" .c)
              lunar-clang -D_GNU_SOURCE=1 "$src" -o "$BUILD_DIR/linux/$name"
        done
    ]],
    install = [[
       	mkdir -p "${INSTALL_DIR}/opt/mlibc-tests"
        cp -r $BUILD_DIR/* "${INSTALL_DIR}/opt/mlibc-tests/"
        cat > ${INSTALL_DIR}/opt/mlibc-tests/run.sh <<'EOF'
]] .. runsh .. [[
EOF
        chmod +x "${INSTALL_DIR}/opt/mlibc-tests/run.sh"

        manifest="${INSTALL_DIR}/opt/mlibc-tests/tests.txt"
        : > "$manifest"

        for suite in posix ansi linux; do
            for binary in "$BUILD_DIR/$suite"/*; do
                name="$(basename "$binary")"
                echo "$suite/$name" >> "$manifest"

                mkdir -p "${INSTALL_DIR}/opt/mlibc-tests/run/$suite"
                cat > "${INSTALL_DIR}/opt/mlibc-tests/run/$suite/$name.sh" <<EOF
#!/usr/bin/bash
echo "MLIBC_TEST_BEGIN $suite/$name"
/opt/mlibc-tests/$suite/$name
status=\$?
echo "MLIBC_TEST_END $suite/$name status=\$status"
exec /usr/bin/bash
EOF
                chmod +x "${INSTALL_DIR}/opt/mlibc-tests/run/$suite/$name.sh"
            done
        done
    ]]
}

return mlibc_tests
