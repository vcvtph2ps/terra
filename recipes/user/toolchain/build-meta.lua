local mlibc_headers = require("recipes.user.toolchain.mlibc_headers")
local mlibc = require("recipes.user.toolchain.mlibc")
local libcxx = require("recipes.user.toolchain.libcxx")
local lunar_clang = require("recipes.user.toolchain.lunar-clang")

return {
    cc = lunar_clang,
    libc_headers = mlibc_headers,
    libc = mlibc,
    libcxx = libcxx,
}
