{
  description = "Lossless Scaling Frame Generation for Linux (Vulkan layer, UI and CLI)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    std = {
      url = "github:Daaboulex/nix-packaging-standard/release";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.git-hooks.follows = "git-hooks";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      imports = [ inputs.std.flakeModules.base ];

      perSystem =
        {
          lib,
          system,
          self',
          ...
        }:
        let
          # lsfg-vk is unfree since upstream relicensed to CC BY-NC-ND on
          # 2026-08-27, so the default nixpkgs instance refuses to evaluate it and
          # every build here (CI included) fails before it starts.
          pkgs = import inputs.nixpkgs {
            inherit system;
            config.allowUnfree = true;
          };
        in
        {
          # "nd" is a real word to typos ("and"), but it is load-bearing here: the
          # nixpkgs licence attribute is literally licenses.cc-by-nc-nd-40 and the
          # licence is named CC BY-NC-ND. Neither can be spelled differently.
          pre-commit.settings.hooks.typos.settings.config.default.extend-words = {
            nd = "nd";
            ND = "ND";
          };

          packages.lsfg-vk = pkgs.callPackage ./package.nix { };
          packages.default = self'.packages.lsfg-vk;

          checks.no-derivative-works =
            let
              inherit (self'.packages) lsfg-vk;
            in
            assert lib.assertMsg (lsfg-vk.meta.license == lib.licenses.cc-by-nc-nd-40)
              "package.nix names a licence other than licenses.cc-by-nc-nd-40, the one lsfg-vk is published under";
            assert lib.assertMsg (lsfg-vk.src.url == "https://git.lsfg-vk.dev/lsfg-vk.git")
              "package.nix fetches lsfg-vk from somewhere other than https://git.lsfg-vk.dev/lsfg-vk.git, upstream's only public source";
            lsfg-vk;

          checks.smoke =
            let
              configWithMultiplier =
                multiplier:
                pkgs.writeText "conf.toml" ''
                  version = 2

                  [global]

                  [[profile]]
                  name = "vkcube"
                  active_in = "vkcube"
                  multiplier = ${toString multiplier}
                '';
            in
            pkgs.runCommand "lsfg-vk-smoke" { } ''
              test -x ${self'.packages.lsfg-vk}/bin/lsfg-vk-ui

              cli=${self'.packages.lsfg-vk}/bin/lsfg-vk-cli
              $cli validate --config ${configWithMultiplier 2}

              status=0
              $cli validate --config ${configWithMultiplier 0} || status=$?
              if [ "$status" -ne 1 ]; then
                echo "lsfg-vk-cli validate exited $status on a profile with multiplier 0, which upstream refuses with 1"
                exit 1
              fi

              touch "$out"
            '';

          checks.layers-match-their-games =
            pkgs.runCommand "lsfg-vk-layers-match-their-games"
              {
                nativeBuildInputs = [
                  pkgs.file
                  pkgs.jq
                ];
              }
              ''
                layer() {
                  manifest=${self'.packages.lsfg-vk}/share/vulkan/implicit_layer.d/VkLayer_LSFGVK_frame_generation$1.json
                  library=$(jq -er .layer.library_path "$manifest")
                  kind=$(file --brief --dereference "$library")
                  if [[ $kind != "ELF $2"* ]]; then
                    echo "$manifest names $library, which is '$kind' and not a $2 library"
                    exit 1
                  fi
                }
                layer "" 64-bit
                ${lib.optionalString pkgs.stdenv.hostPlatform.isx86_64 "layer .x86 32-bit"}
                touch "$out"
              '';

          checks.gui-starts-bare = inputs.std.lib.guiStartsBare {
            inherit pkgs;
            app = self'.packages.lsfg-vk;
            absent = { };
          };

          apps.lsfg-vk-ui = {
            type = "app";
            program = "${self'.packages.lsfg-vk}/bin/lsfg-vk-ui";
            meta.description = "Configuration UI for the lsfg-vk Lossless Scaling frame-generation Vulkan layer";
          };
          apps.lsfg-vk-cli = {
            type = "app";
            program = "${self'.packages.lsfg-vk}/bin/lsfg-vk-cli";
            meta.description = "Validates, benchmarks and debugs the lsfg-vk Lossless Scaling frame-generation Vulkan layer";
          };
          apps.default = self'.apps.lsfg-vk-ui;
        };

      flake.overlays.default = final: _prev: {
        lsfg-vk = final.callPackage ./package.nix { };
      };
    };
}
