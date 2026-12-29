local target = require("recipes.helpers.target")
local ia64_toolchain = require("recipes.system.tools.ia64_toolchain")
local kernel = require("recipes.system.kernel")

local env = {
    ARCH = chariot.target_arch,
}

--- Define a kernel driver
--- @param pkg { name: string, version: string, revision: number, architectures?: string[], source: SourceRef?, dependencies?: Dependency[], runtime_dependencies?: PackageRef[], env?: table<string, string | number>, configure?: string, build?: string, install: string }
--- @return PackageRef?
--- @note `architectures` lists the architectures the package supports (default: all supported).
function LunarDriver(pkg)
    local architectures = pkg.architectures or target.supportedArchitectures
    pkg.architectures = nil

    if not table.contains(architectures, chariot.target_arch) then
        return nil
    end

    pkg.env = table.merge(env, pkg.env or {})
    local dependencies = pkg.dependencies or {}

    pkg.dependencies = table.concat_lists(dependencies, {
        kernel.headers,
        kernel.kernel,

    })

    if chariot.target_arch == "ia64" then
        table.insert(pkg.dependencies, ia64_toolchain)
    else
        pkg.dependencies = table.concat_lists(pkg.dependencies, { "clang", "llvm", "lld" })
    end

    return Package(pkg)
end
