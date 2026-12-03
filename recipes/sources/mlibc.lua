local mlibc_source = Source {
    name = "mlibc",
    Git("https://github.com/vcvtph2ps/lunar-mlibc.git", "5838d16ff62be5e7a66167162f0d61467014c8ba"),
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
