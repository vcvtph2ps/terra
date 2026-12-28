{
  pkgs,
  lib ? pkgs.lib,
}:
let
  inherit (pkgs) fetchgit fetchurl stdenv;

  target = "ia64-linux-gnu";
  binutilsVersion = "2.44";
  gccVersion = "15.2.0";
  qemuVersion = "11.0.50";

  binutilsSrc = fetchurl {
    url = "mirror://gnu/binutils/binutils-${binutilsVersion}.tar.gz";
    hash = "sha256-DN12d3oN/T3Tpj8hXwMCCN25HCNh0rzAKs7A8cFrai4=";
  };

  gccSrc = fetchurl {
    url = "mirror://gnu/gcc/gcc-${gccVersion}/gcc-${gccVersion}.tar.gz";
    hash = "sha256-cpTWXMGgVYy4Fa8MqMd2PYb3oxGZeU7eP2MMDRsKVyM=";
  };
  keycodemapdb = fetchgit {
    url = "https://gitlab.com/qemu-project/keycodemapdb.git";
    rev = "f5772a62ec52591ff6870b7e8ef32482371f22c6";
    hash = "sha256-EQrnBAXQhllbVCHpOsgREzYGncMUPEIoWFGnjo+hrH4=";
  };

  softfloat = fetchgit {
    url = "https://gitlab.com/qemu-project/berkeley-softfloat-3.git";
    rev = "b64af41c3276f97f0e181920400ee056b9c88037";
    hash = "sha256-Yflpx+mjU8mD5biClNpdmon24EHg4aWBZszbOur5VEA=";
  };

  testfloat = fetchgit {
    url = "https://gitlab.com/qemu-project/berkeley-testfloat-3.git";
    rev = "e7af9751d9f9fd3b47911f51a5cfd08af256a9ab";
    hash = "sha256-inQAeYlmuiRtZm37xK9ypBltCJ+ycyvIeIYZK8a+RYU=";
  };
  toolchain = stdenv.mkDerivation {
    pname = "ia64-linux-gnu-toolchain";
    version = gccVersion;
    dontUnpack = true;
    hardeningDisable = [
      "format"
      "fortify"
    ];
    CFLAGS = "-O2";
    CXXFLAGS = "-O2 -fno-char8_t";
    nativeBuildInputs = with pkgs; [
      bison
      file
      flex
      gawk
      m4
      perl
      texinfo
      which
    ];
    buildInputs = with pkgs; [
      gmp
      libmpc
      mpfr
    ];

    configurePhase = ''
      runHook preConfigure

      mkdir -p sources binutils-build gcc-build
      tar -xf ${binutilsSrc} -C sources
      tar -xf ${gccSrc} -C sources
      chmod -R u+w sources
      ( cd binutils-build
        ../sources/binutils-${binutilsVersion}/configure \
          --target=${target} \
          --prefix=$out \
          --disable-nls \
          --disable-multilib \
          --disable-werror \
          --disable-shared
      )
      make -C binutils-build -j$NIX_BUILD_CORES
      make -C binutils-build install
      export PATH=$out/bin:$PATH

      ( cd gcc-build
        ../sources/gcc-${gccVersion}/configure \
          --target=${target} \
          --prefix=$out \
          --enable-languages=c \
          --without-headers \
          --disable-bootstrap \
          --disable-multilib \
          --disable-nls \
          --disable-shared \
          --disable-libssp \
          --disable-libquadmath \
          --disable-libgomp \
          --disable-libatomic \
          --disable-libvtv \
          --disable-libsanitizer \
          --disable-threads \
          --disable-decimal-float \
          --disable-fixed-point \
          --with-gmp-include=${lib.getDev pkgs.gmp}/include \
          --with-gmp-lib=${lib.getLib pkgs.gmp}/lib \
          --with-mpfr-include=${lib.getDev pkgs.mpfr}/include \
          --with-mpfr-lib=${lib.getLib pkgs.mpfr}/lib \
          --with-mpc-include=${lib.getDev pkgs.libmpc}/include \
          --with-mpc-lib=${lib.getLib pkgs.libmpc}/lib
      )

      runHook postConfigure
    '';

    buildPhase = ''
      runHook preBuild

      make -C gcc-build -j$NIX_BUILD_CORES all-gcc
      make -C gcc-build -j$NIX_BUILD_CORES all-target-libgcc

      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall

      make -C gcc-build install-gcc
      make -C gcc-build install-target-libgcc

      runHook postInstall
    '';

    enableParallelBuilding = true;

    meta = {
      description = "Freestanding ${target} cross toolchain (binutils + GCC + libgcc)";
      platforms = lib.platforms.unix;
    };
  };

  qemu = stdenv.mkDerivation {
    pname = "qemu-system-ia64";
    version = qemuVersion;

    src = fetchgit {
      url = "https://github.com/syunnPC/qemu-system-ia64.git";
      rev = "e9acca324dd82d19421549431dfe7610b3152419";
      hash = "sha256-G9iXSgue3p7PIqkkdIb4xgxxQWqf9+Uf/qLN+o+4Kl4=";
    };

    patches = [ ];

    nativeBuildInputs = with pkgs; [
      bison
      bzip2
      flex
      gettext
      git
      meson
      ninja
      perl
      pkg-config
      python3
      python3Packages.distlib
      python3Packages.setuptools
      python3Packages.wheel
      toolchain
    ];

    buildInputs = with pkgs; [
      SDL2
      SDL2_image
      dtc
      glib
      libdrm
      libepoxy
      libgbm
      libslirp
      pixman
      zlib
      zstd
    ];
    preConfigure = ''
      export CROSS=${target}-

      cp -a ${keycodemapdb} subprojects/keycodemapdb
      cp -a ${softfloat} subprojects/berkeley-softfloat-3
      cp -a ${testfloat} subprojects/berkeley-testfloat-3
      chmod -R u+w subprojects/keycodemapdb \
        subprojects/berkeley-softfloat-3 subprojects/berkeley-testfloat-3

      for name in berkeley-softfloat-3 berkeley-testfloat-3; do
        cp -a subprojects/packagefiles/$name/. subprojects/$name/
      done
    '';
    configurePhase = ''
      runHook preConfigure

      mkdir -p qemu-build
      ( cd qemu-build
        ../configure \
          --prefix=$out \
          --target-list=ia64-softmmu \
          --cross-prefix=${target}- \
          --ninja=${pkgs.ninja}/bin/ninja \
          --disable-werror \
          --disable-docs \
          --disable-tools \
          --disable-gtk \
          --disable-spice \
          --disable-vnc \
          --disable-libssh \
          --disable-curl \
          --disable-gio \
          --enable-sdl \
          --enable-opengl \
          --enable-fdt=system \
          --enable-slirp
      )

      runHook postConfigure
    '';

    buildPhase = ''
      runHook preBuild
      export CROSS=${target}-
      unset AS CC LD OBJCOPY SIZE

      ninja -C qemu-build -j$NIX_BUILD_CORES
      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall
      ninja -C qemu-build install
      runHook postInstall
    '';

    enableParallelBuilding = true;

    meta = {
      description = "QEMU with the IA-64 (Itanium) softmmu target and IA-64 firmware";
      mainProgram = "qemu-system-ia64";
      platforms = lib.platforms.linux;
    };
  };
in
{
  inherit toolchain qemu;
}
