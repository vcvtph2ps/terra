local target = require("recipes.helpers.target")

--- @todo maybe upstream?
--- @param list string[]
--- @param value string
--- @return boolean
function table.contains(list, value)
    for _, entry in ipairs(list) do
        if entry == value then
            return true
        end
    end
    return false
end

if not table.contains(target.supportedArchitectures, chariot.target_arch) then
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

require("recipes.helpers.gnu")
require_recursive("recipes/helpers")
require_recursive("recipes/system")
require_recursive("recipes/user/helpers")
require_recursive("recipes/user/sources")
require_recursive("recipes/user/tools")
require_recursive("recipes/user/toolchain")
require_recursive("recipes/user/packages")
