local gcc = require("recipes.user.tools.gnu.gcc")
local mlibc_headers = require("recipes.user.toolchain.mlibc_headers")
local mlibc = require("recipes.user.toolchain.mlibc")
local libstdcxx = require("recipes.user.toolchain.gnu.libstdcxx")
local libgcc = require("recipes.user.toolchain.gnu.libgcc")

return {
    cc = gcc,
    libc_headers = mlibc_headers,
    libc = mlibc,
    libcxx = libstdcxx,
    compiler_rt = libgcc
}
