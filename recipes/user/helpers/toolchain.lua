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

--- Concatenate two lists into a new list, keeping order.
--- @todo remove this once https://github.com/chariot-build/chariot/pull/26 is merged
--- @param list1 any[]
--- @param list2 any[]
--- @return any[]
function table.concat_lists(list1, list2)
    local result = {}
    for _, v in ipairs(list1) do
        result[#result + 1] = v
    end
    for _, v in ipairs(list2) do
        result[#result + 1] = v
    end
    return result
end

--- Define a target package with the shared lunar toolchain environment.
--- @param pkg { name: string, version: string, revision: number, source: SourceRef?, dependencies?: Dependency[], runtime_dependencies?: PackageRef[], env?: table<string, string | number>, configure?: string, build?: string, install: string }
--- @return PackageRef
function LunarPackage(pkg)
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
