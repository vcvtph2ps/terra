if chariot.target_arch == "ia64" then
    return require("recipes.user.toolchain.gnu.libc-build-meta")
else
    return require("recipes.user.toolchain.llvm.libc-build-meta")
end
