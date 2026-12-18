{
  description = "Container Status MQTT Home Assistant";

  nixConfig.extra-substituters = [ "https://giggio.cachix.org" ];

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    fenix = {
      url = "github:nix-community/fenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    naersk = {
      url = "github:nix-community/naersk";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      fenix,
      naersk,
      git-hooks,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          overlays = [ fenix.overlays.default ];
        };
        lib = pkgs.lib;

        rustToolchain = pkgs.fenix.complete.withComponents [
          "cargo"
          "clippy"
          "rust-src"
          "rustc"
          "rustfmt"
          "rust-analyzer"
        ];
        rustFiles = "\\.rs$|(^|/)Cargo\\.(toml|lock)$";
        # Installed by the dev shell's hook in whatever clone enters it.
        hooks = git-hooks.lib.${system}.run {
          src = ./.;
          hooks = {
            clippy = {
              enable = true;
              name = "clippy";
              entry = "${rustToolchain}/bin/cargo clippy --all-targets --all-features -- -D warnings";
              files = rustFiles;
              pass_filenames = false;
              language = "system";
            };
            # Formats in place: the commit fails once, and passes after the formatted files are added.
            rustfmt = {
              enable = true;
              name = "rustfmt";
              entry = "${rustToolchain}/bin/cargo fmt";
              files = rustFiles;
              pass_filenames = false;
              language = "system";
            };
          };
        };

        buildForTarget = import ./cross-build.nix {
          inherit nixpkgs;
          inherit lib;
          inherit system;
          inherit fenix;
          inherit naersk;
        };
      in
      {
        packages = {
          x86_64-gnu = buildForTarget { target = "x86_64-unknown-linux-gnu"; }; # this will link to nix libraries and wont work in any other Linux system
          x86_64 = buildForTarget {
            target = "x86_64-unknown-linux-musl";
            binary_suffix = "x86_64";
          };
          x86_64_test = buildForTarget {
            target = "x86_64-unknown-linux-musl";
            mode = "test";
          };
          x86_64_clippy = buildForTarget {
            target = "x86_64-unknown-linux-musl";
            mode = "clippy";
          };
          aarch64 = buildForTarget {
            target = "aarch64-unknown-linux-musl";
            binary_suffix = "aarch64";
          };
          default =
            pkgs.runCommand "cmha-all-outputs" # builds outputs to be used by conteiner images only, statically linked
              {
                buildInputs = [
                  self.packages.${system}.x86_64_test
                  self.packages.${system}.x86_64_clippy
                ];
              }
              ''
                mkdir -p $out/bin
                ln -s ${self.packages.${system}.x86_64}/bin/cmha $out/bin/cmha_x86_64
                ln -s ${self.packages.${system}.aarch64}/bin/cmha $out/bin/cmha_aarch64
              '';
        };
        devShells.default = pkgs.mkShell {
          shellHook = hooks.shellHook;
          nativeBuildInputs =
            with pkgs.buildPackages;
            [
              rustToolchain
              cargo-nextest
              yq-go
              gnumake
              bacon
              forgejo-runner
              cachix
            ]
            ++ hooks.enabledPackages;
        };
        formatter = pkgs.nixpkgs-fmt;
      }
    );
}
