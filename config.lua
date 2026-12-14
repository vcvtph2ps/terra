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
require_recursive("recipes/user/sources")
require_recursive("recipes/user/tools")
require_recursive("recipes/user/toolchain")
require_recursive("recipes/user/packages")
