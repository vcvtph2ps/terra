local fabricate = require("recipes.system.tools.fabricate")
local clang_tidy_plugin = require("recipes.system.tools.clang-tidy-plugin")
local kernel = require("recipes.system.kernel")
local ia64_toolchain = require("recipes.system.tools.ia64_toolchain")

local prekernel_source = Source {
    name = "prekernel",
    base = Git("https://github.com/vcvtph2ps/theia.git", "161af98f835cfb7236024016f529679c47e65432"),
    dependencies = { kernel.kernel, fabricate },
    prepare = [[
        fabricate fetch --deps-config fab/fab-deps.toml
        cp $SYSROOT_DIR/kernel.o $SOURCE_DIR/kernel.o
    ]]
}

local compiler = "clang"
if chariot.target_arch == "ia64" then
    compiler = "gcc"
end

local prekernel_dependencies = {
    clang_tidy_plugin,
    fabricate,

    "nasm", compiler, "clang-tidy", "lld", "llvm", "ninja-build", "tree",
    "python3", "zstd",
}

if chariot.target_arch == "ia64" then
    table.insert(prekernel_dependencies, ia64_toolchain)
end

local prekernel = Package {
    name = "prekernel",
    version = "1.0",
    revision = 1,
    source = prekernel_source,
    dependencies = prekernel_dependencies,
    env = {
        ARCH = chariot.target_arch,
        BUILD_TYPE = chariot.options["build_type"] or "debug"
    },
    configure = [[
        fabricate setup \
            --build-dir=$BUILD_DIR \
            --project-dir=$SOURCE_DIR \
            --prefix=/ \
            --option=buildtype="$BUILD_TYPE" \
            --option=arch="$ARCH" \
            --config fab/fab.lua \
            --deps-config fab/fab-deps.toml
    ]],
    build = [[
        set --
        if [ "$ARCH" = "ia64" ]; then
            mkdir -p "$BUILD_DIR/tidy"
            sed -E 's/"?(-ffixed-r13|-mconstant-gp|-mfixed-range=f16-f127)"?,?//g' \
                "$BUILD_DIR/compile_commands.json" > "$BUILD_DIR/tidy/compile_commands.json"

            set -- -p "$BUILD_DIR/tidy" -extra-arg=-Wno-unknown-warning-option -extra-arg=-Wno-pedantic
            for arg in --target=x86_64-none-elf -D__ia64__=1 -D__ia64=1 \
                       -U__x86_64__ -U__amd64__ -U__x86_64 -U__amd64; do
                set -- "$@" "-extra-arg-before=$arg"
            done

        fi
        run-clang-tidy \
            -load /usr/local/lib/clang-tidy-plugins/libelysium-tidy.so \
            -source-filter "^.*/prekernel/pre_kernel/.*\\.c\$" \
            -header-filter "^.*/prekernel/pre_kernel/.*\\.h\$" \
            -config-file $SOURCE_DIR/.clang-tidy \
            -use-color \
            "$@"

        ninja -j$PARALLELISM
    ]],
    install = [[
        fabricate install --build-dir=$BUILD_DIR --dest-dir=$INSTALL_DIR
        install $SOURCE_DIR/support/tartarus.cfg $INSTALL_DIR
        install $SOURCE_DIR/support/limine.conf $INSTALL_DIR
    ]]
}

return {
    source = prekernel_source,
    package = prekernel
}
