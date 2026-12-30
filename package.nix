{
  lib,
  stdenv,
  fetchgit,
  cmake,
  pkg-config,
  makeDesktopItem,
  makeWrapper,
  vulkan-headers,
  vulkan-loader,
  pkgsi686Linux,
  qt6,
}:

stdenv.mkDerivation rec {
  pname = "lsfg-vk";
  version = "2.1.0-unstable-2026-12-22";

  # why: this server is upstream's only public source, and it serves clones only under the .git suffix
  src = fetchgit {
    url = "https://git.lsfg-vk.dev/lsfg-vk.git";
    rev = "c75507c6896ca57c65aac4f90f655f5f8814be4b";
    hash = "sha256-ESEhMBocJssqVzHKRC5w+AnSwo3b4SBgnp1VVxwCoqk=";
  };

  nativeBuildInputs = [
    cmake
    pkg-config
    makeWrapper
    qt6.wrapQtAppsHook
  ];

  buildInputs = [
    vulkan-headers
    vulkan-loader
    qt6.qtbase
    qt6.qtdeclarative
  ];

  # v2 renamed LSFGVK_BUILD_VK_LAYER and dropped LSFGVK_INSTALL_XDG_FILES; the
  # old names would be accepted silently as unused cache entries and build the
  # wrong thing. LSFGVK_MANAGED is upstream's own flag for distro packaging.
  cmakeFlags = [
    "-DLSFGVK_BUILD_LAYER=ON"
    "-DLSFGVK_BUILD_UI=ON"
    "-DLSFGVK_BUILD_CLI=ON"
    "-DLSFGVK_MANAGED=ON"
    "-DLSFGVK_LAYER_LIBRARY_PATH=${placeholder "out"}/lib/liblsfg-vk-layer.so"
  ];

  passthru = lib.optionalAttrs stdenv.hostPlatform.isx86_64 {
    # why: upstream works its pipelines out while compiling, and a 32-bit GCC runs out of address space on them
    layer32 = pkgsi686Linux.clangStdenv.mkDerivation {
      inherit pname version src;
      nativeBuildInputs = [
        cmake
        pkg-config
      ];
      buildInputs = [
        pkgsi686Linux.vulkan-headers
        pkgsi686Linux.vulkan-loader
      ];
      cmakeFlags = [
        "-DLSFGVK_LAYER_MULTILIB_X86=ON"
        "-DLSFGVK_BUILD_LAYER=ON"
        "-DLSFGVK_BUILD_UI=OFF"
        "-DLSFGVK_BUILD_CLI=OFF"
        "-DLSFGVK_MANAGED=ON"
        "-DLSFGVK_LAYER_LIBRARY_PATH=${placeholder "out"}/lib/liblsfg-vk-layer.x86.so"
      ];
      meta = {
        inherit (meta) license;
      };
    };
  };

  # why: Qt names the window after the program's file, and upstream's entry waits for a name its program never sets
  menuEntry = makeDesktopItem {
    name = "gay.pancake.lsfg-vk-ui";
    desktopName = "Configure lsfg-vk";
    comment = "Easy to use configuration editor for lsfg-vk.";
    exec = "lsfg-vk-ui";
    icon = "gay.pancake.lsfg-vk-ui";
    categories = [ "Settings" ];
    keywords = [
      "gaming"
      "graphics"
      "configuration"
    ];
    startupWMClass = "lsfg-vk-ui";
  };

  postInstall = ''
    install -m644 ${menuEntry}/share/applications/* -t $out/share/applications
  ''
  + lib.optionalString stdenv.hostPlatform.isx86_64 ''
    ln -s ${passthru.layer32}/share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation.x86.json \
      $out/share/vulkan/implicit_layer.d/
  '';

  # Prevent wrapQtAppsHook from auto-wrapping all binaries —
  # the CLI doesn't use Qt and shouldn't get Qt env vars
  dontWrapQtApps = true;

  postFixup = ''
    # why: a wrapped program is called .lsfg-vk-ui-wrapped, and Qt reads no name from a file that starts with a dot
    mkdir -p $out/libexec
    mv $out/bin/lsfg-vk-ui $out/libexec/
    makeQtWrapper $out/libexec/lsfg-vk-ui $out/bin/lsfg-vk-ui \
      --prefix LD_LIBRARY_PATH : "${vulkan-loader}/lib"

    # Wrap CLI with just Vulkan loader (no Qt needed)
    wrapProgram $out/bin/lsfg-vk-cli \
      --prefix LD_LIBRARY_PATH : "${vulkan-loader}/lib"
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    cd "$NIX_BUILD_TOP/$sourceRoot"
    rm -r "$cmakeBuildDir"
    if ! diff -r "$src" .; then
      echo "the source that was compiled is not the one upstream published, see the difference above. lsfg-vk is CC BY-NC-ND 4.0: NoDerivatives means a modified build may not be distributed. Change the toolchain or dependencies instead, or take it upstream"
      exit 1
    fi
    runHook postInstallCheck
  '';

  meta = with lib; {
    description = "Vulkan frame generation layer using Lossless Scaling (requires owning Lossless Scaling on Steam)";
    longDescription = ''
      lsfg-vk is a Vulkan layer that hooks into Vulkan applications and generates
      additional frames using Lossless Scaling's frame generation algorithm.
      Works with native Linux games and Windows games via Wine/Proton.

      Includes:
      - lsfg-vk: Implicit Vulkan layer for frame generation
      - lsfg-vk-ui: Qt6/QML graphical configuration interface with per-game profiles
      - lsfg-vk-cli: Command-line tool for benchmarking and config validation
    '';
    homepage = "https://lsfg-vk.dev";
    # Relicensed from GPLv3 on 2026-08-27. CC BY-NC-ND is not a free licence:
    # NonCommercial and NoDerivatives both fail the FSF criteria, so nixpkgs
    # marks it unfree and it needs allowUnfree. NoDerivatives is also why this
    # derivation must never patch the source -- a patched build is a derivative.
    license = licenses.cc-by-nc-nd-40;
    platforms = lib.platforms.linux;
    mainProgram = "lsfg-vk-ui";
    maintainers = [
      {
        name = "Daaboulex";
        github = "Daaboulex";
        githubId = 39669593;
      }
    ];
  };
}
