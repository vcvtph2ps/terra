local prefix = chariot.target_arch .. "-lunar-"
local gnu_toolchain = chariot.target_arch == "ia64"

local compiler_env
if gnu_toolchain then
    compiler_env = {
        CC = prefix .. "gcc",
        CXX = prefix .. "g++",
        CPP = prefix .. "gcc -E",
        CXXCPP = prefix .. "g++ -E",

        AR = prefix .. "ar",
        NM = prefix .. "nm",
        RANLIB = prefix .. "ranlib",
        STRIP = prefix .. "strip",
        OBJCOPY = prefix .. "objcopy",
        OBJDUMP = prefix .. "objdump",
        LD = prefix .. "ld",
    }
else
    compiler_env = {
        CC = "lunar-clang",
        CXX = "lunar-clang++",
        CPP = "lunar-clang -E",
        CXXCPP = "lunar-clang++ -E",

        AR = "llvm-ar",
        NM = "llvm-nm",
        RANLIB = "llvm-ranlib",
        STRIP = "llvm-strip",
        OBJCOPY = "llvm-objcopy",
        OBJDUMP = "llvm-objdump",
        LD = "ld.lld",
    }
end

local env = table.merge({ TARGET_ARCH = chariot.target_arch }, compiler_env)

local build_meta = require("recipes.user.toolchain.build-meta")
local target = require("recipes.helpers.target")

--- Define a target package with the shared lunar toolchain environment.
--- @param pkg { name: string, version: string, revision: number, architectures?: string[], source: SourceRef?, dependencies?: Dependency[], runtime_dependencies?: PackageRef[], env?: table<string, string | number>, configure?: string, build?: string, install: string }
--- @return PackageRef?
--- @note `architectures` lists the architectures the package supports (default: all supported).
function LunarPackage(pkg)
    local architectures = pkg.architectures or target.supportedArchitectures
    pkg.architectures = nil

    if not table.contains(architectures, chariot.target_arch) then
        return nil
    end

    pkg.env = table.merge(env, pkg.env or {})
    local dependencies = pkg.dependencies or {}
    local runtime_dependencies = pkg.runtime_dependencies or {}

    pkg.dependencies = table.concat_lists(dependencies, {
        build_meta.cc,
        build_meta.libc_headers,
        build_meta.libc,
        build_meta.libcxx,
        build_meta.compiler_rt,
    })

    pkg.runtime_dependencies = table.concat_lists(runtime_dependencies, {
        build_meta.libc,
        build_meta.libcxx,
        build_meta.compiler_rt,
    })

    return Package(pkg)
end

return {
    env = env,
}
