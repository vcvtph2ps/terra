local target = require("recipes.helpers.target")
--- Every architecture the Lunar userspace knows how to build for.
local SUPPORTED_ARCHITECTURES = {}
for arch, _ in pairs(target.targetTriple) do
    SUPPORTED_ARCHITECTURES[#SUPPORTED_ARCHITECTURES + 1] = arch
end
table.sort(SUPPORTED_ARCHITECTURES)

--- @param list string[]
--- @param value string
--- @return boolean
local function list_contains(list, value)
    for _, entry in ipairs(list) do
        if entry == value then
            return true
        end
    end
    return false
end

if not list_contains(SUPPORTED_ARCHITECTURES, chariot.target_arch) then
    error("Invaild architecture")
end

local function require_recursive(path)
    for _, entry in ipairs(chariot.list_dir(path)) do
        if entry.is_dir then
            require_recursive(path .. "/" .. entry.filename)
        else
            local ext = entry.filename:match("^.+%.(.+)$")
            if ext == "lua" then
                require(string.gsub(path, "%/", ".") .. "." .. entry.filename:gsub("%.[^%.]+$", ""))
            end
        end
    end
end

require_recursive("recipes/helpers")
require_recursive("recipes/system")
require_recursive("recipes/user/helpers")
require_recursive("recipes/user/sources")
require_recursive("recipes/user/tools")
require_recursive("recipes/user/toolchain")
require_recursive("recipes/user/packages")
