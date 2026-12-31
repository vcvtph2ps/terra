local fabricate = require("recipes.system.tools.fabricate")
local clang_tidy_plugin = require("recipes.system.tools.clang-tidy-plugin")
local ksym = require("recipes.system.tools.ksym")
local ia64_toolchain = require("recipes.system.tools.ia64_toolchain")

local kernel_source = Source {
    name = "kernel",
    base = Git("https://github.com/vcvtph2ps/lunar.git", "99b341e311d37050b696639d0a946e18f54d4ca4"),
    dependencies = {
        fabricate,
        "git",
    },
    prepare = [[
        fabricate fetch --deps-config fab/fab-deps.toml
        bash "$SOURCE_DIR/scripts/gen-version.sh"
    ]]
}

local kernel_headers = Package {
    name = "kernel-headers",
    version = "1.0",
    revision = 1,
    source = kernel_source,
    install = [[
        mkdir -p "$INSTALL_DIR$PREFIX/include/lunar"
        cp -r $SOURCE_DIR/kernel/include/* "$INSTALL_DIR$PREFIX/include/lunar/"
    ]]
}

local compiler = "clang"
if chariot.target_arch == "ia64" then
    compiler = "gcc"
end

local kernel_dependencies = {
    fabricate,
    clang_tidy_plugin,

    "nasm", compiler, "clang-tidy", "lld", "llvm", "ninja-build",
    "python3", "zstd"
}

if chariot.target_arch == "ia64" then
    table.insert(kernel_dependencies, ia64_toolchain)
end

local kernel = Package {
    name = "kernel",
    version = "1.0",
    revision = 1,
    source = kernel_source,
    dependencies = kernel_dependencies,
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
            -quiet \
            -load /usr/local/lib/clang-tidy-plugins/libelysium-tidy.so \
            -source-filter "^.*/kernel/src/.*\\.c\$" \
            -header-filter "^.*/kernel/(include|src)/.*\\.h\$" \
            -config-file $SOURCE_DIR/.clang-tidy \
            -use-color \
            "$@"

        ninja -j$PARALLELISM
        llvm-objcopy --strip-debug \
            "$BUILD_DIR/output/kernel.elf" "$BUILD_DIR/output/kernel.load.elf"
        zstd -19 -q -c "$BUILD_DIR/output/kernel.load.elf" > "$BUILD_DIR/output/kernel.elf.zst"

    ]],
    install = [[
        fabricate install --build-dir=$BUILD_DIR --dest-dir=$INSTALL_DIR

        OBJCOPY="llvm-objcopy"

        case $ARCH in
            x86_64)
                OBJCOPY_OUTPUT="elf64-x86-64"
                OBJCOPY_ARCH="i386:x86-64"
                ;;
            riscv64)
                OBJCOPY_OUTPUT="elf64-littleriscv"
                OBJCOPY_ARCH="riscv"
                ;;
            ia64)
                OBJCOPY="ia64-linux-gnu-objcopy"
                OBJCOPY_OUTPUT="elf64-ia64-little"
                OBJCOPY_ARCH="ia64"
                ;;
            *)
                echo "Unknown architecture: $ARCH"
                exit 1
                ;;
        esac

        if [ "$ARCH" != "ia64" ]; then
            "$OBJCOPY" \
                --input-target binary \
                --redefine-sym _binary__chariot_build_output_kernel_elf_zst_start=_binary_kernel_elf_start \
                --redefine-sym _binary__chariot_build_output_kernel_elf_zst_end=_binary_kernel_elf_end \
                --redefine-sym _binary__chariot_build_output_kernel_elf_zst_size=_binary_kernel_elf_size \
                --output-target $OBJCOPY_OUTPUT \
                --binary-architecture $OBJCOPY_ARCH \
                --set-section-alignment .data=16 \
                $BUILD_DIR/output/kernel.elf.zst $INSTALL_DIR/kernel.o
        else
            "$OBJCOPY" \
                --input-target binary \
                --redefine-sym _binary__chariot_build_output_kernel_elf_start=_binary_kernel_elf_start \
                --redefine-sym _binary__chariot_build_output_kernel_elf_end=_binary_kernel_elf_end \
                --redefine-sym _binary__chariot_build_output_kernel_elf_size=_binary_kernel_elf_size \
                --output-target $OBJCOPY_OUTPUT \
                --binary-architecture $OBJCOPY_ARCH \
                --set-section-alignment .data=16 \
                $BUILD_DIR/output/kernel.elf $INSTALL_DIR/kernel.o
        fi
    ]]
}

local kernel_symbols = Package {
    name = "kernel_symbols",
    version = "1.0",
    revision = 1,
    dependencies = { kernel, ksym, "llvm" },
    build = [[
        llvm-nm -S $SYSROOT_DIR/kernel.elf -n > ./kernel_symbols.txt
        ksym ./kernel_symbols.txt ./kernel.ksym
    ]],
    install = [[
        install kernel.ksym $INSTALL_DIR
    ]]
}

return { source = kernel_source, headers = kernel_headers, kernel = kernel, symbols = kernel_symbols }
