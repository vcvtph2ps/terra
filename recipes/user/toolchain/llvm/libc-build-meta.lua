local lunar_clang = require("recipes.user.toolchain.llvm.lunar-clang")
local basic_compiler_rt = require("recipes.user.toolchain.llvm.basic-compiler-rt")
local libcxx_headers = require("recipes.user.toolchain.llvm.libcxx_headers")

return {
    cc = lunar_clang,
    compiler_rt = basic_compiler_rt,
    libcxx_headers = libcxx_headers,
}
