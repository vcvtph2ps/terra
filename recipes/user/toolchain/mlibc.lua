local pkgconf = require("recipes.user.tools.pkgconf")
local support_source = require("recipes.user.sources.support")
local mlibc_source = require("recipes.user.sources.mlibc")
local mlibc_headers = require("recipes.user.toolchain.mlibc_headers")
local libc_build_meta = require("recipes.user.toolchain.libc-build-meta")

local dependencies = {
    "meson", "git", "cmake",
    mlibc_headers,
    pkgconf,
    support_source,
}
if libc_build_meta.cc then
    table.insert(dependencies, libc_build_meta.cc)
end
if libc_build_meta.compiler_rt then
    table.insert(dependencies, libc_build_meta.compiler_rt)
end
if libc_build_meta.libcxx_headers then
    table.insert(dependencies, libc_build_meta.libcxx_headers)
end

local runtime_dependencies = {}
if libc_build_meta.compiler_rt then
    table.insert(runtime_dependencies, libc_build_meta.compiler_rt)
end

local libgcc_dependency = chariot.target_arch == "ia64" and "true" or "false"

local mlibc = Package {
    name = "mlibc",
    version = "1.0",
    revision = 1,
    source = mlibc_source,
    dependencies = dependencies,
    runtime_dependencies = runtime_dependencies,
    env = {
        TARGET_ARCH = chariot.target_arch,
    },
    configure = [[
        CXXFLAGS="-nostdinc++" \
        meson setup \
            --cross-file "$SOURCES_DIR/support/$TARGET_ARCH/lunar.cross" \
            --prefix=$PREFIX \
            --libdir=lib \
            --buildtype=debug \
            -Dno_headers=true \
            -Ddefault_library=both \
            -Dbuild_tests=false \
            -Duse_freestnd_hdrs=disabled \
            -Dlibgcc_dependency=]] .. libgcc_dependency .. [[ \
            $SOURCE_DIR
    ]],
    build = [[
        ninja -j$PARALLELISM
    ]],
    install = [[
        DESTDIR=$INSTALL_DIR ninja install
    ]],
}

return mlibc
