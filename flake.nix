{
  description = "Vulkan loader for Scarlet";

  nixConfig = {
    extra-substituters = [ "https://scarlet-rust-toolchain.cachix.org" ];
    extra-trusted-public-keys = [
      "scarlet-rust-toolchain.cachix.org-1:p+coBExi0nNTIvWF/oM9H9/1/GhwFtqGZ2Vs+4pYl6o="
    ];
  };

  inputs = {
    # The Scarlet toolchain and its Cargo builder.
    scarlet-rust-nix.url = "github:petitstrawberry/scarlet-rust-nix/4fc8f51c28700bcdf99d3e6a9df8efe7345ccef7";
    # The toolchain's own package set, so its cached builds are reused.
    nixpkgs.follows = "scarlet-rust-nix/nixpkgs";
    # Vulkan-Headers 1.4.365, matching this loader.
    vulkan-headers = {
      url = "github:KhronosGroup/Vulkan-Headers/c46850864f4661461b0f6cb9922c058ffea4915e";
      flake = false;
    };
    # LLVM libc, whose conversion and scanning code the native loader links.
    llvm-src = {
      url = "github:petitstrawberry/llvm-project/5733bea91affcb26db1f9f4d7459b22c79756c13";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      scarlet-rust-nix,
      vulkan-headers,
      llvm-src,
      ...
    }:
    let
      lib = nixpkgs.lib;
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
    in
    {
      # Scarlet artifacts, for Scarlet images to compose:
      #
      #   scarlet-<arch>  the native loader as native/bundle.toml stages it:
      #                   lib/libvulkan.so.1, its lib/libvulkan.so link and
      #                   the licenses under share/licenses
      packages = lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          llvm = pkgs.llvmPackages_21;
          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./CMakeLists.txt
              ./LICENSE.txt
              ./LICENSES
              ./loader
              ./scripts
              ./native
            ];
          };
          scarlet =
            arch: target:
            scarlet-rust-nix.lib.buildRustPackage {
              inherit pkgs src target;
              name = "vulkan-loader-scarlet-${arch}";
              dir = "native";
              lockFile = "native/Cargo.lock";
              cargoHash = "sha256-mlO8aqN8b4cpK8bQ09Z+65WJxcI9tduN6+cxeJLOyvU=";
              package = "scarlet-vulkan-loader";
              libraries = [ "vulkan" ];
              # Inputs native/build.rs reads; see native/README.md.
              env = {
                VULKAN_HEADERS_SOURCE_DIR = "${vulkan-headers}";
                SCARLET_LLVM_LIBC_SOURCE_DIR = "${llvm-src}/libc";
                SCARLET_NATIVE_CC = "${llvm.clang-unwrapped}/bin/clang";
                SCARLET_NATIVE_CXX = "${llvm.clang-unwrapped}/bin/clang++";
                SCARLET_NATIVE_AR = "${llvm.llvm}/bin/llvm-ar";
                SCARLET_NATIVE_RANLIB = "${llvm.llvm}/bin/llvm-ranlib";
                SCARLET_NATIVE_NM = "${llvm.llvm}/bin/llvm-nm";
                LIBCLANG_PATH = "${llvm.libclang.lib}/lib";
              };
              # The Vulkan-Headers install configures a host C/C++ project; the
              # builder's raw Clang cannot link host programs.
              preBuild = ''
                export CC=${pkgs.stdenv.cc}/bin/cc CXX=${pkgs.stdenv.cc}/bin/c++
              '';
              postInstall = ''
                mv $out/lib/libvulkan.so $out/lib/libvulkan.so.1
                ln -s libvulkan.so.1 $out/lib/libvulkan.so
                mkdir -p $out/share/licenses/Vulkan-Loader $out/share/licenses/LLVM
                cp -R ${src}/LICENSE.txt ${src}/LICENSES $out/share/licenses/Vulkan-Loader/
                cp ${llvm-src}/LICENSE.TXT $out/share/licenses/LLVM/LICENSE.TXT
              '';
            };
        in
        {
          scarlet-aarch64 = scarlet "aarch64" "aarch64-unknown-scarlet";
          scarlet-riscv64 = scarlet "riscv64" "riscv64gc-unknown-scarlet";
        }
      );
    };
}
