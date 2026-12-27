local mlibc_headers = require("recipes.user.toolchain.mlibc_headers")
local mlibc = require("recipes.user.toolchain.mlibc")
local basic_compiler_rt = require("recipes.user.toolchain.llvm.basic-compiler-rt")
local lunar_clang = require("recipes.user.toolchain.llvm.lunar-clang")
local libcxx = require("recipes.user.toolchain.llvm.libcxx")

return {
    cc = lunar_clang,
    libc_headers = mlibc_headers,
    libc = mlibc,
    libcxx = libcxx,
    compiler_rt = basic_compiler_rt
}
