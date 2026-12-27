if chariot.target_arch == "ia64" then
    return require("recipes.user.toolchain.gnu.build-meta")
else
    return require("recipes.user.toolchain.llvm.build-meta")
end
