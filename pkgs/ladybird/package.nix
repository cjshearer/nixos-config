{
  prev,
  lib,
  stdenv,
  fetchFromGitHub,
  rustPlatform,
  callPackage,
  pdfjs,
  chromium-hsts-preload-list,
  curlFull,
  brotli,
  cpptrace,
  fast-float,
  ffmpeg,
  fontconfig,
  harfbuzz,
  libavif,
  angle,
  libGL,
  libjpeg_turbo,
  libpsl,
  libedit,
  libwebp,
  libyuv,
  mimalloc,
  openssl,
  qt6Packages,
  sdl3,
  simdutf,
  skia,
  wuffs,
  icu78,
  simdjson,
  sqlite,
  zlib,
  zmij,
  dbus,
  elfutils,
  libpulseaudio,
  libva,
  glib,
  libdrm,
  pipewire,
  vulkan-headers,
  vulkan-loader,
  vulkan-memory-allocator,
  cargo,
  cmake,
  gitMinimal,
  ninja,
  pkg-config,
  python3,
  rustc,
  glslang,
}:
let
  version = "2026.49.0";
  src = fetchFromGitHub {
    owner = "LadybirdBrowser";
    repo = "ladybird";
    tag = version;
    hash = "sha256-P8SBFuEftjYbs85nrwYSmRmnkuUaXcgmJ8/e3To4C10=";
    nativeBuildInputs = [ gitMinimal ];
    # Keep the commit shown in About Ladybird when building from an archive.
    postFetch = ''
      gzip -dc "$renamed" | {
        git get-tar-commit-id > "$out/REVISION" || exit 1
        cat > /dev/null
      }
    '';
  };
  llvmLibcHeaders = callPackage ./llvm-libc-headers.nix { };
in
# replace with upstream when this is merged: https://github.com/NixOS/nixpkgs/pull/584562
assert
  lib.assertMsg
    (prev.ladybird.version == "0-unstable-2026-11-01")
    "ladybird: upstream moved past 0-unstable-2026-11-01; check whether PR #584562 has landed and drop this overlay";
prev.ladybird.overrideAttrs (old: {
  inherit version src;

  cargoDeps = rustPlatform.fetchCargoVendor {
    pname = "ladybird";
    inherit version src;
    hash = "sha256-0jiEBBP3RWUe5w7sSaBKMHytIsLPPa3rWbvJDc3sEkQ=";
  };

  patches = lib.optionals stdenv.hostPlatform.isLinux [
    ./linux-native-egl.patch
  ];

  postPatch = ''
    # https://github.com/LadybirdBrowser/ladybird/pull/12751
    # New Rust releases can deprecate APIs used by this snapshot.
    substituteInPlace Meta/CMake/rust_crate.cmake \
      --replace-fail 'set(RUSTC_TARGET_FLAGS -Dwarnings ' 'set(RUSTC_TARGET_FLAGS '

    # Use nixpkgs' FFmpeg without the suffix used by Ladybird's bundled copy.
    substituteInPlace Meta/CMake/check_for_dependencies.cmake \
      --replace-fail libavcodec-ladybird libavcodec \
      --replace-fail libavutil-ladybird libavutil \
      --replace-fail libswresample-ladybird libswresample

    # Install the same PDF viewer assets and integration patch as the vcpkg build.
    cp -r ${pdfjs}/share/pdf.js pdfjs
    chmod -R u+w pdfjs
    patch -d pdfjs -p1 < Meta/CMake/vcpkg/overlay-ports/pdfjs/0001-ladybird-embed.patch

    # Don't set absolute paths in RPATH
    substituteInPlace Meta/CMake/lagom_install_options.cmake \
      --replace-fail "\''${CMAKE_INSTALL_BINDIR}" "bin" \
      --replace-fail "\''${CMAKE_INSTALL_LIBDIR}" "lib"
  ''
  + lib.optionalString stdenv.hostPlatform.isLinux ''
    # FFmpeg is opened with dlopen, so Nix's RPATH shrinker drops its directories.
    substituteInPlace Libraries/LibMediaCodecs/CMakeLists.txt \
      --replace-fail "\''${LADYBIRD_BUNDLED_AVCODEC_SONAME}" '$<TARGET_FILE:BundledFFmpeg::AVCODEC>' \
      --replace-fail "\''${LADYBIRD_BUNDLED_LIBSWRESAMPLE_SONAME}" '$<TARGET_FILE:BundledFFmpeg::LIBSWRESAMPLE>'

    substituteInPlace Services/Compositor/main.cpp \
      --replace-fail '@NIX_NATIVE_EGL@' '${lib.getLib libGL}/lib/libEGL.so.1'
    substituteInPlace Libraries/LibSandbox/GpuDriverPaths.cpp \
      --replace-fail '@NIX_DRIVER_LINK@' '${libGL.driverLink}' \
      --replace-fail '@NIX_STORE_DIR@' '${builtins.storeDir}'
  '';

  preConfigure = ''
    # Use upstream's PDF.js discovery with our patched distribution.
    cmakeFlagsArray+=("-DPDFJS_DIR=$PWD/pdfjs")

    # HSTS preload data is the only remaining downloaded data cache.
    mkdir -p build/Caches
    cmakeFlagsArray+=("-DLADYBIRD_CACHE_DIR=$PWD/build/Caches")

    mkdir build/Caches/HSTSPreload
    cp ${chromium-hsts-preload-list}/share/chromium-hsts-preload-list/transport_security_state_static.json build/Caches/HSTSPreload
  '';

  nativeBuildInputs = [
    cargo
    cmake
    gitMinimal
    ninja
    pkg-config
    python3
    rustPlatform.cargoSetupHook
    rustc
    qt6Packages.wrapQtAppsHook
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [ glslang ];

  buildInputs = [
    curlFull
    brotli
    cpptrace
    fast-float
    ffmpeg
    fontconfig
    harfbuzz
    libavif
    angle # libEGL
    libGL
    libjpeg_turbo
    libpsl
    libedit
    libwebp
    libyuv
    llvmLibcHeaders
    (mimalloc.overrideAttrs (prev: {
      # Ladybird uses heap APIs removed in mimalloc 3.
      version = "2.2.7";
      src = fetchFromGitHub {
        owner = "microsoft";
        repo = "mimalloc";
        tag = "v2.2.7";
        hash = "sha256-z9qMOTcGkURblZChXDGfQ58hrql52lG6EE1NQmxxuj0=";
      };
      # Upstream disables block padding to avoid inflating allocation size classes.
      cmakeFlags = prev.cmakeFlags ++ [ (lib.cmakeBool "MI_NO_PADDING" true) ];
    }))
    openssl
    qt6Packages.qtbase
    sdl3
    simdutf
    (skia.overrideAttrs (prev: {
      # Ladybird also uses Skia's color management API directly.
      gnFlags = prev.gnFlags ++ [
        "extra_cflags+=[\"-DSKCMS_DLL\"]"
      ];
      postInstall =
        (prev.postInstall or "")
        + lib.optionalString stdenv.hostPlatform.isDarwin ''
          # Ladybird's native font loader uses SkTypeface_Mac::MakeFromStream.
          install -Dm644 ../../src/ports/SkTypeface_mac_ct.h \
            $out/include/skia/src/ports/SkTypeface_mac_ct.h
          install -Dm644 ../../src/utils/mac/SkUniqueCFRef.h \
            $out/include/skia/src/utils/mac/SkUniqueCFRef.h
        '';
    }))
    wuffs
    icu78
    simdjson
    sqlite
    zlib
    zmij
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    dbus
    elfutils
    libpulseaudio
    libva
    glib
    libdrm
    pipewire
    qt6Packages.qtpositioning
    qt6Packages.qtsvg
    qt6Packages.qtwayland
    vulkan-headers
    vulkan-loader
    vulkan-memory-allocator
  ];

  cmakeFlags = [
    # Disable network operations
    "-DENABLE_NETWORK_DOWNLOADS=OFF"
    # Nix manages updates. This also disables Sparkle on macOS.
    (lib.cmakeBool "LADYBIRD_ENABLE_UPDATE_CHECK" false)
    (lib.cmakeFeature "LADYBIRD_VERSION" version)
    # Ladybird requires icu 78, but without this flag the default icu
    # from other dependencies gets picked up instead.
    (lib.cmakeFeature "ICU_ROOT" (toString icu78.dev))
    # Upstream defaults to -Ctarget-cpu=native for Rust, which cc-wrapper
    # cannot strip; target a portable baseline instead.
    (lib.cmakeBool "LADYBIRD_BASELINE_CPU_TARGET" true)
  ]
  ++ lib.optionals stdenv.hostPlatform.isLinux [
    "-DCMAKE_INSTALL_LIBEXECDIR=libexec"
  ];

  env = { };

  meta = old.meta // {
    mainProgram = "ladybird";
  };
})
