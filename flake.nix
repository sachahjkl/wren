{
  description = "Web browser";

  # The binary cache that the CI fills: nix run and nix develop download what it already built.
  nixConfig = {
    extra-substituters = ["https://cache.froment.software"];
    extra-trusted-public-keys = ["homelab-cache-1:ZaUHSv8slKsAKc9kd0AGI8p1HUjUumfho7ShgUVlnUg="];
  };

  inputs = {
    # The toolkit and Lexbor, at their submodules' commits: a flake fetched from GitHub is a tarball without submodules
    # (trame docs/toolbox.md, "The flake's toolkit"). Keeping Trame as a flake reuses its prebuilt `formula` and
    # `native` derivations from https://cache.froment.software.
    trame = {
      url = "github:sachahjkl/trame/962aff95ad6618c7928ebc949f68aa6320bf4006";
    };
    lexbor = {
      url = "github:lexbor/lexbor/7e278c0188489bfce6b71ced0cc900cbb31e6244";
      flake = false;
    };
    nixpkgs.url = "https://flakehub.com/f/NixOS/nixpkgs/0.1";
    rust-overlay = {
      url = "https://flakehub.com/f/oxalica/rust-overlay/0.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    git-hooks = {
      url = "https://flakehub.com/f/cachix/git-hooks.nix/0.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    rust-overlay,
    git-hooks,
    trame,
    lexbor,
  }: let
    system = "x86_64-linux";
    inherit (nixpkgs) lib;
    pkgs = import nixpkgs {
      inherit system;
      overlays = [rust-overlay.overlays.default];
      # PolyForm Strict: this flake's own package only
      config.allowUnfreePredicate = p: lib.getName p == "wren";
    };

    # The Rust of the CI (.github/actions/setup/action.yml).
    rust = pkgs.rust-bin.stable."1.99.1";

    inherit (trame.packages.${system}) formula;
    trameNative = trame.packages.${system}.native;

    # What the browser opens with dlopen when it makes a window or a GPU device, beside what it links (docs/portability.md).
    # src/desktop/nixos_linux.fm installs the same list for a downloaded copy (the test nixos_libraries_follow_the_flake).
    runtimeLibs = with pkgs; [
      alsa-lib
      fontconfig
      freetype
      libopus
      libxkbcommon
      vulkan-loader
      wayland
      libxcb
      libxcb-cursor
      libglvnd
      libfido2
    ];

    # Odin is kept only for native/js/odin (freestanding_wasm32 guest); the browser and tools compile with Formula.
    odinTag = "dev-2026-11a";
    odin = pkgs.stdenv.mkDerivation {
      pname = "odin";
      version = odinTag;
      src = pkgs.fetchurl {
        url = "https://github.com/odin-lang/Odin/releases/download/${odinTag}/odin-linux-amd64-${odinTag}.tar.gz";
        sha256 = "65c9f6e97d6f8a30930e151f270ce5aeaa98fe8b2ba49fe067394e2af04f7618";
      };
      nativeBuildInputs = [pkgs.autoPatchelfHook pkgs.makeWrapper];
      buildInputs = [pkgs.stdenv.cc.cc.lib pkgs.zlib pkgs.libxml2 pkgs.zstd pkgs.ncurses];
      dontBuild = true;
      dontStrip = true;
      sourceRoot = ".";
      # the libraries of vendor/ that Wren does not use (raylib wants X11...)
      autoPatchelfIgnoreMissingDeps = true;
      installPhase = ''
        runHook preInstall
        root="$(dirname "$(find . -maxdepth 3 -name odin -type f | head -1)")"
        mkdir -p "$out/lib/odin" "$out/bin"
        cp -r "$root"/. "$out/lib/odin/"
        makeWrapper "$out/lib/odin/odin" "$out/bin/odin" \
          --set-default ODIN_ROOT "$out/lib/odin" \
          --prefix PATH : ${lib.makeBinPath [pkgs.clang pkgs.lld]}
        runHook postInstall
      '';
    };

    # wren-vault, the Vault's helper: a separate program (GPL-3.0) that this Wren pins in vault.version, its version and
    # the SHA-256 of its Linux program, read from that file so the package and `wrentool vault pin` agree. It goes beside
    # the browser's executable, where the Vault looks in the Nix store (src/md/features/vault-helper-delivery.md).
    vaultPin = let
      lines = lib.splitString "\n" (builtins.readFile ./vault.version);
      words = key: lib.filter (w: w != "") (lib.splitString " " (lib.findFirst (lib.hasPrefix "${key} ") "" lines));
    in {
      version = lib.elemAt (words "version") 1;
      sha256 = lib.elemAt (words "linux-x64") 2;
    };
    vaultHelper = pkgs.fetchurl {
      url = "https://github.com/sachahjkl/wren-vault/releases/download/v${vaultPin.version}/wren-vault-${vaultPin.version}-linux-x64";
      inherit (vaultPin) sha256;
    };
    vaultLicense = pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/sachahjkl/wren-vault/v${vaultPin.version}/LICENSE";
      hash = "sha256-OXLcl0T2SZ8Pmy2/dmlvKuetivmyPd5m1q+Gyd+zaYY=";
    };

    # APP_VERSION of src/browser/about.fm
    version = let
      line = lib.findFirst (lib.hasPrefix "APP_VERSION ") "" (lib.splitString "\n" (builtins.readFile ./src/browser/about.fm));
    in
      builtins.head (builtins.match ''APP_VERSION[[:space:]]*::[[:space:]]*"([^"]+)".*'' line);

    # The revision the about page shows: g<short hash>, "+" for uncommitted changes (src/tools/wrentool/builder/builder.fm).
    commit = lib.replaceStrings ["-dirty"] ["+"] (self.shortRev or self.dirtyShortRev or "dev");
    commitDate = let
      d = self.lastModifiedDate or "";
    in
      lib.optionalString (d != "") "${builtins.substring 0 4 d}-${builtins.substring 4 2 d}-${builtins.substring 6 2 d}";

    desktopItem = pkgs.makeDesktopItem {
      name = "wren";
      desktopName = "Wren";
      genericName = "Web Browser";
      comment = "Web browser";
      exec = "wren %U";
      icon = "wren";
      startupNotify = true;
      startupWMClass = "wren";
      categories = ["Network" "WebBrowser"];
      keywords = ["Internet" "WWW" "Browser" "Web" "WebAssembly"];
      # a launcher's right click (the same as src/desktop/identity.fm DESKTOP_ACTIONS)
      actions = {
        new-window = {
          name = "New Window";
          exec = "wren --new-window";
        };
        new-private-window = {
          name = "New Private Window";
          exec = "wren --private";
        };
      };
      # http(s), the links that open in Wren (src/desktop/links.fm), browser.desktop_integration.file_types
      mimeTypes = [
        "x-scheme-handler/http"
        "x-scheme-handler/https"
        "x-scheme-handler/wren-http"
        "x-scheme-handler/wren-https"
        "x-scheme-handler/wren-about"
        "text/html"
        "application/xhtml+xml"
        "image/svg+xml"
        "image/webp"
        "image/avif"
      ];
    };

    # Wren's Rust static library (libwren_native.a, release profile with fat LTO), built in its own derivation so
    # changes to Formula sources or unrelated toolkit crates do not invalidate Cargo.
    trameNativeText = builtins.path {
      name = "trame-native-text";
      path = "${trame}/native/text";
    };
    trameNativeA11y = builtins.path {
      name = "trame-native-a11y";
      path = "${trame}/native/a11y";
    };
    wrenNative = pkgs.stdenv.mkDerivation {
      name = "wren-native";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [(lib.fileset.difference ./native ./native/js) ./.cargo/config.toml];
      };
      postUnpack = ''
        mkdir -p $sourceRoot/ext/trame/native
        ln -s ${trameNativeText} $sourceRoot/ext/trame/native/text
        ln -s ${trameNativeA11y} $sourceRoot/ext/trame/native/a11y
      '';
      cargoDeps = pkgs.rustPlatform.importCargoLock {
        lockFile = ./native/Cargo.lock;
        # (rav1d from its fork's branch: native/Cargo.toml, [patch.crates-io])
        outputHashes."rav1d-1.1.0" = "sha256-QAe6cprdwbaWWBkPRXPKRwa0Kt1Zdamr4hGnlXtC1OA=";
      };
      nativeBuildInputs = [
        rust.minimal
        pkgs.clang
        pkgs.lld
        pkgs.nasm
        pkgs.pkg-config
      ];
      buildInputs = [pkgs.alsa-lib pkgs.libopus pkgs.fontconfig pkgs.stdenv.cc.cc.lib];
      configurePhase = ''
        runHook preConfigure
        export HOME="$TMPDIR"
        # the crates of native/Cargo.lock, vendored: cargo makes no request. The vendor's own config, not crates.io's
        # alone: it also replaces the git sources ([patch.crates-io] rav1d), which offline cargo cannot clone.
        mkdir -p "$HOME/.cargo"
        sed "s|directory = \"cargo-vendor-dir\"|directory = \"$cargoDeps\"|" "$cargoDeps/.cargo/config.toml" > "$HOME/.cargo/config.toml"
        export CARGO_NET_OFFLINE=true
        runHook postConfigure
      '';
      buildPhase = ''
        runHook preBuild
        cargo build --profile release --locked --manifest-path native/Cargo.toml --target-dir build/native-linux/target -p wren_native --features text
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        install -Dm644 build/native-linux/target/release/libwren_native.a "$out/libwren_native.a"
        runHook postInstall
      '';
    };

    # Wren's WebAssembly JavaScript engine (pre-initialized snapshot, compressed fallback, precompiled machine code),
    # built in its own derivation so browser/layout/style/DOM edits do not rebuild the JS engine.
    wrenJsEngine = pkgs.stdenv.mkDerivation {
      name = "wren-js";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.intersection (lib.fileset.fileFilter (f: !lib.hasSuffix "_test.fm" f.name && !lib.hasSuffix "_test.odin" f.name) ./.) (lib.fileset.unions [
          ./native/js
          ./src/jscapi
          ./src/wasm
          ./src/js
          ./src/host
          ./src/base
          ./src/trace
          ./src/tools/buildjs
          ./src/tools/jsengine
          ./src/tools/tooling
        ]);
      };
      WREN_TOOLKIT = "${trame}";
      nativeBuildInputs = [
        formula
        odin
        pkgs.clang
        pkgs.lld
        pkgs.pkg-config
      ];
      buildInputs = [pkgs.alsa-lib pkgs.libopus pkgs.fontconfig pkgs.stdenv.cc.cc.lib];
      NIX_ENFORCE_PURITY = 0;
      configurePhase = ''
        runHook preConfigure
        mkdir -p build/native-linux build/js
        cp ${wrenNative}/libwren_native.a build/native-linux/libwren_native.a
        runHook postConfigure
      '';
      buildPhase = ''
        runHook preBuild
        formula build --emit obj --collection wb=src --collection trame="$WREN_TOOLKIT/src" --collection vendor="$WREN_TOOLKIT/vendor" src/tools/buildjs -o build/buildjs.o
        cc -no-pie build/buildjs.o -lm -ldl -lpthread -o build/buildjs
        rm -f build/buildjs.o
        ( ulimit -s 65536 && ./build/buildjs )
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        install -Dm644 build/js/wren_js.wasm "$out/wren_js.wasm"
        install -Dm644 build/js/wren_js_raw.wasm "$out/wren_js_raw.wasm"
        install -Dm644 build/js/wren_js.wasmz "$out/wren_js.wasmz"
        install -Dm644 build/js/wren_js.code "$out/wren_js.code"
        install -Dm644 build/js/STAMP "$out/STAMP"
        runHook postInstall
      '';
    };

    wrenTool = pkgs.stdenv.mkDerivation {
      name = "wrentool";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [./src ./vault.version];
      };
      nativeBuildInputs = [formula];
      buildPhase = ''
        formula build --emit obj --collection wb=src --collection trame=${trame}/src --collection vendor=${trame}/vendor src/tools/wrentool -o wrentool.o
        cc -no-pie wrentool.o -lm -ldl -lpthread -o wrentool
      '';
      installPhase = ''
        install -Dm755 wrentool "$out/bin/wrentool"
      '';
    };

    wrenLexbor = pkgs.stdenv.mkDerivation {
      name = "wren-lexbor";
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [./src/shim ./src/tools/wrentool/deps/lexbor.fm];
      };
      nativeBuildInputs = [wrenTool pkgs.clang];
      WREN_LEXBOR_COMMIT = lexbor.rev;
      buildPhase = ''
        mkdir -p ext
        ln -s ${lexbor} ext/lexbor
        WREN_REPO="$PWD" CC=clang wrentool build lexbor
      '';
      installPhase = ''
        mkdir -p "$out"
        cp build/lexbor-linux/{liblexbor.a,STAMP} "$out/"
      '';
    };

    wrenDeps = pkgs.runCommand "wren-dependencies" {} ''
      mkdir -p "$out/native-linux"
      ln -s ${wrenNative}/libwren_native.a "$out/native-linux/libwren_native.a"
      ln -s ${wrenJsEngine} "$out/js"
      ln -s ${wrenLexbor} "$out/lexbor-linux"
      ln -s ${wrenTool}/bin/wrentool "$out/wrentool"
    '';

    wren = pkgs.stdenv.mkDerivation {
      pname = "wren";
      inherit version;
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.difference ./. (lib.fileset.unions (map lib.fileset.maybeMissing [./site ./wpt ./.github ./build ./build.bat ./ext/trame ./ext/lexbor]));
      };
      WREN_TOOLKIT = "${trame}";
      postUnpack = ''
        mkdir -p $sourceRoot/ext
        ln -s ${lexbor} $sourceRoot/ext/lexbor
      '';

      nativeBuildInputs = [
        formula
        pkgs.clang
        pkgs.lld
        pkgs.pkg-config
        pkgs.autoPatchelfHook
        pkgs.makeWrapper
        pkgs.copyDesktopItems
      ];
      # (dbus: wren-vault's Secret Service store links it)
      buildInputs = [pkgs.alsa-lib pkgs.libopus pkgs.fontconfig pkgs.stdenv.cc.cc.lib pkgs.dbus.lib];
      # the libraries it opens with dlopen go in its RUNPATH; the GPU driver is the system's (/run/opengl-driver)
      runtimeDependencies = runtimeLibs;
      desktopItems = [desktopItem];
      separateDebugInfo = true;
      # leave build/wren unstripped so separateDebugInfo extracts full symbols into $debug before stripping $out
      WREN_KEEP_SYMBOLS = "1";
      # libwren_native.a comes from wrenNative above (input-addressed by Nix)
      WREN_PREBUILT_NATIVE = "1";
      WREN_LEXBOR_COMMIT = lexbor.rev;
      TRAME_NATIVE_PREBUILT = "${trameNative}";
      # linking static archives outside the store requires relaxing the linker wrapper purity check
      NIX_ENFORCE_PURITY = 0;

      WREN_SOURCE_COMMIT = commit;
      WREN_SOURCE_DATE = commitDate;

      configurePhase = ''
        runHook preConfigure
        export HOME="$TMPDIR"
        mkdir -p build/tmp build/wasmtime
        cp native/wasmtime_capi/LICENSE build/wasmtime/LICENSE
        cp -RL ${wrenDeps}/. build/
        chmod -R u+w build
        runHook postConfigure
      '';

      buildPhase = ''
        runHook preBuild
        ./build/wrentool build release
        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        install -Dm755 build/wren "$out/libexec/wren/wren"
        # dialogs (zenity) and links to other programs (xdg-open)
        makeWrapper "$out/libexec/wren/wren" "$out/bin/wren" \
          --prefix PATH : ${lib.makeBinPath [pkgs.zenity pkgs.xdg-utils]}
        # every size the logo is drawn at (wrentool logo): a bar that asks for one at a fractional scale takes it, not a smaller one stretched
        for icon in assets/icons/*.png; do
          size=$(basename "$icon" .png)
          install -Dm644 "$icon" "$out/share/icons/hicolor/''${size}x''${size}/apps/wren.png"
        done
        install -Dm644 -t "$out/share/doc/wren" LICENSE THIRD_PARTY.md
        # wren-vault beside the executable (autoPatchelfHook gives it the store's libraries), its licence and where its
        # source is, as the tar.gz carries them
        install -Dm755 ${vaultHelper} "$out/libexec/wren/wren-vault"
        install -Dm644 ${vaultLicense} "$out/share/doc/wren/wren-vault-LICENSE.txt"
        echo "wren-vault ${vaultPin.version}, a separate program under the GNU GPL version 3 only. Its source: https://github.com/sachahjkl/wren-vault/tree/v${vaultPin.version}" > "$out/share/doc/wren/wren-vault-SOURCE.txt"
        runHook postInstall
      '';

      meta = {
        description = "Web browser";
        homepage = "https://github.com/sachahjkl/wren";
        license = lib.licenses.unfree; # PolyForm Strict
        platforms = [system];
        mainProgram = "wren";
      };
    };

    preCommit = git-hooks.lib.${system}.run {
      src = ./.;
      package = pkgs.prek;
      hooks = {
        alejandra.enable = true;
        deadnix.enable = true;
        statix.enable = true;
      };
    };
  in {
    packages.${system} = {
      inherit wren odin formula;
      trame-native = trameNative;
      wren-native = wrenNative;
      wren-js = wrenJsEngine;
      wren-deps = wrenDeps;
      default = wren;
    };

    apps.${system}.default = {
      type = "app";
      program = lib.getExe wren;
      meta.description = "Web browser";
    };

    checks.${system} = {
      inherit wren;
      pre-commit = preCommit;
    };

    formatter.${system} = pkgs.alejandra;

    # nix develop: the tools of ./build.sh and of the tests, and the libraries a development build opens at run time.
    devShells.${system}.default = pkgs.mkShell {
      packages =
        [
          formula
          odin
          rust.default
        ]
        ++ (with pkgs; [
          clang
          lld
          nasm
          pkg-config
          unzip
          xz
          go
          git
          curl
          xvfb-run
        ])
        ++ preCommit.enabledPackages;
      # (dbus: wrentool build vault links the helper's Secret Service store to libdbus)
      buildInputs = runtimeLibs ++ [pkgs.mesa pkgs.dbus];
      LIBRARY_PATH = lib.makeLibraryPath runtimeLibs;
      # (the pre-commit hook runs first: with LD_LIBRARY_PATH already exported its tools crash and it wipes
      # .pre-commit-config.yaml)
      shellHook =
        preCommit.shellHook
        + ''
          export TRAME_NATIVE_PREBUILT=${trameNative}
          export XDG_DATA_DIRS="${pkgs.mesa}/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
          export TRAME_TEST_LAVAPIPE=${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json
          export LD_LIBRARY_PATH="${lib.makeLibraryPath (runtimeLibs ++ [pkgs.mesa])}"
        '';
    };
  };
}
