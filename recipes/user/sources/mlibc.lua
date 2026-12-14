local mlibc_source = Source {
    name = "mlibc",
    Git("https://github.com/vcvtph2ps/lunar-mlibc.git", "f0f2dbad98e007b67e8b6be760073ea063f883bf"),
    patches = {
        "patches/mlibc/1.patch",
        "patches/mlibc/2.patch",
        "patches/mlibc/3.patch",
    },
    dependencies = {
        "meson", "git"
    },
    prepare = [[
        meson subprojects download
    ]]
}

return mlibc_source
