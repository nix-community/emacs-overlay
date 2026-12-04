self: super:
let
  mkGitEmacs = namePrefix: jsonFile: { ... }@args:
    let
      repoMeta = super.lib.importJSON jsonFile;
      fetcher =
        if repoMeta.type == "savannah" then
          super.fetchgit
        else if repoMeta.type == "github" then
          super.fetchFromGitHub
        else if repoMeta.type == "codeberg" then
          super.fetchFromCodeberg
        else
          throw "Unknown repository type ${repoMeta.type}!";
    in
    builtins.foldl'
      (drv: fn: fn drv)
      super.emacs
      ([

        (drv: drv.override ({ srcRepo = true; withXwidgets = false; } // args))

        (
          drv: drv.overrideAttrs (
            old: {
              name = "${namePrefix}-${repoMeta.version}";
              inherit (repoMeta) version;
              src = fetcher (builtins.removeAttrs repoMeta [ "type" "version" ]);

              # fixes segfaults that only occur on aarch64-linux (#264)
              configureFlags = old.configureFlags ++
                               super.lib.optionals (super.stdenv.hostPlatform.isLinux && super.stdenv.hostPlatform.isAarch64)
                                 [ "--enable-check-lisp-object-type" ];

              postPatch = old.postPatch + ''
                substituteInPlace lisp/loadup.el \
                --replace-warn '(emacs-repository-get-version)' '"${repoMeta.rev}"' \
                --replace-warn '(emacs-repository-get-branch)' '"master"'
              '';
            }
          )
        )

        (
          drv: drv.overrideAttrs (
            old: {
              patches =
                let
                  inherit (super.lib) versionOlder versionAtLeast optionals;
                  inapplicablePatches =
                    optionals (versionAtLeast old.version "31") [
                      "fix-off-by-one-mistake-80851-CVE-2026-6861.patch"
                      "nullify-read-symbol-shorthands-around-risky-intern-calls-80574.patch"
                      "01_all_treesit-0.26.patch?id=d0f47979806d9be5a190fdb4ffa1bde439b2d616"
                      "02_all_ts-query-pred.patch?id=86190bf195b3e17108372d8ad89eb57037180dd2"
                      "CVE-2026-79992.patch"
                      "/nix/store/jm6hjlhhy87gwyx6dk659qq7krpc3liw-inhibit-lexical-cookie-warning-67916.patch"
                      "/nix/store/fll9x55c8ixljiynbpxnxrnqwncnbpm4-backport-tramp-get-connection-local-criteria-30.patch"
                    ]
                    ++ optionals (versionOlder "31.1" old.version) [
                      "CVE-2024-53920.patch"
                      "CVE-2026-108976.patch"
                    ] ++ optionals (versionOlder "31.1.90" old.version) [
                      "fix-arbitrary-code-execution-in-dot-dir-locals-dot-el-handling.patch"
                      "fix-regression-after--fix-arbitrary-code-execution-in-dot-dir-locals-dot-el-handling.patch"
                    ];
                  isApplicable = patch: !(builtins.elem patch.name or patch inapplicablePatches);
                in
                builtins.filter isApplicable old.patches;
            }
          )
        )

        # reconnect pkgs to the built emacs
        (
          drv:
          let
            result = drv.overrideAttrs (old: {
              passthru = old.passthru // {
                pkgs = self.emacsPackagesFor result;
              };
            });
          in
          result
        )
      ]);

  emacs-git = let base = (mkGitEmacs "emacs-git" ../repos/emacs/emacs-master.json) { };
                  emacs = emacs-git;
              in
                base.overrideAttrs (
                  oa: {
                    passthru = oa.passthru // {
                        pkgs = oa.passthru.pkgs.overrideScope (eself: esuper: { inherit emacs; });
                    };
                  });

  emacs-git-pgtk = let base = (mkGitEmacs "emacs-git-pgtk" ../repos/emacs/emacs-master.json) { withPgtk = true; };
                   emacs = emacs-git-pgtk;
               in base.overrideAttrs (
                 oa: {
                    passthru = oa.passthru // {
                        pkgs = oa.passthru.pkgs.overrideScope (eself: esuper: { inherit emacs; });
                    };
                 });

  emacs-unstable = let base = (mkGitEmacs "emacs-unstable" ../repos/emacs/emacs-unstable.json) { };
                       emacs = emacs-unstable;
                   in
                     base.overrideAttrs (
                       oa: {
                         passthru = oa.passthru // {
                           pkgs = oa.passthru.pkgs.overrideScope (eself: esuper: { inherit emacs; });
                         };
                       });

  emacs-unstable-pgtk = let base = (mkGitEmacs "emacs-unstable-pgtk" ../repos/emacs/emacs-unstable.json) { withPgtk = true; };
                            emacs = emacs-unstable-pgtk;
                        in
                          base.overrideAttrs (
                            oa: {
                              passthru = oa.passthru // {
                                pkgs = oa.passthru.pkgs.overrideScope (eself: esuper: { inherit emacs; });
                              };
                            });

  emacs-igc = let base = (mkGitEmacs "emacs-igc" ../repos/emacs/emacs-feature_igc3.json) { };
                  emacs = emacs-igc;
              in
                base.overrideAttrs (
                  oa: {
                    configureFlags = oa.configureFlags ++ [ "--with-mps=yes" ];
                    passthru = oa.passthru // {
                      pkgs = oa.passthru.pkgs.overrideScope (eself: esuper: { inherit emacs; });
                    };
                  });

  emacs-igc-pgtk = let base = (mkGitEmacs "emacs-igc-pgtk" ../repos/emacs/emacs-feature_igc3.json) { withPgtk = true; };
                       emacs = emacs-igc-pgtk;
                   in
                     base.overrideAttrs (
                       oa: {
                         configureFlags = oa.configureFlags ++ [ "--with-mps=yes" ];
                         passthru = oa.passthru // {
                           pkgs = oa.passthru.pkgs.overrideScope (eself: esuper: { inherit emacs; });
                         };
                       });

  # Native Wayland backend rendered with Skia (no GTK or X).
  # See https://codeberg.org/ezemtsov/emacs
  mkPwaylEmacs = namePrefix: jsonFile:
                let base = (mkGitEmacs namePrefix jsonFile) {
                      withX = false;
                      withToolkitScrollBars = false;
                    };
                    emacs = base.overrideAttrs (
                    oa: {
                      nativeBuildInputs = oa.nativeBuildInputs ++ [ super.wayland-scanner ];
                      buildInputs = oa.buildInputs ++ (with super; [
                        skia
                        libepoxy
                        wayland
                        wayland-protocols
                        libxkbcommon
                        fontconfig
                        freetype
                        giflib
                        libjpeg
                        libpng
                        librsvg
                        libtiff
                      ]);
                      # Without X, nixpkgs disables image formats that pwayl supports.
                      configureFlags =
                        let
                          filterFlags = [ "--without-gif" "--without-jpeg" "--without-png" "--without-tiff" ];
                        in
                        builtins.filter
                          (flag: !(builtins.elem flag filterFlags))
                          oa.configureFlags
                        ++ [
                          "--with-pwayl"
                          "--with-skia"
                          "--with-rsvg"
                          "--with-gif"
                          "--with-jpeg"
                          "--with-png"
                          "--with-tiff"
                        ];
                      passthru = oa.passthru // {
                        pkgs = oa.passthru.pkgs.overrideScope (eself: esuper: { inherit emacs; });
                      };
                      meta = oa.meta // {
                        platforms = super.lib.platforms.linux;
                      };
                    });
                in
                  emacs;

  emacs-pwayl = mkPwaylEmacs "emacs-pwayl" ../repos/emacs/emacs-pwayl.json;

  emacs-git-pwayl = mkPwaylEmacs "emacs-git-pwayl" ../repos/emacs/emacs-git-pwayl.json;

  emacs-git-nox = (
    (
      emacs-git.override {
        withNS = false;
        withX = false;
        withGTK3 = false;
        withWebP = false;
      }
    ).overrideAttrs (
      oa: {
        name = "${oa.name}-nox";
      }
    )
  );

  emacs-unstable-nox = (
    (
      emacs-unstable.override {
        withNS = false;
        withX = false;
        withGTK3 = false;
        withWebP = false;
      }
    ).overrideAttrs (
      oa: {
        name = "${oa.name}-nox";
      }
    )
  );

in
{
  inherit emacs-git emacs-unstable;

  inherit emacs-git-pgtk emacs-unstable-pgtk;

  inherit emacs-git-nox emacs-unstable-nox;

  inherit emacs-igc emacs-igc-pgtk;

  inherit emacs-pwayl emacs-git-pwayl;

  emacsWithPackagesFromUsePackage = import ../elisp.nix { pkgs = self; };

  emacsWithPackagesFromPackageRequires = import ../packreq.nix { pkgs = self; };

} // super.lib.optionalAttrs (super.config.allowAliases or true) {
  emacsGcc = builtins.trace "emacsGcc has been renamed to emacs-git, please update your expression." emacs-git;
  emacsGitNativeComp = builtins.trace "emacsGitNativeComp has been renamed to emacs-git, please update your expression." emacs-git;
  emacsGitTreeSitter = builtins.trace "emacsGitTreeSitter has been renamed to emacs-git, please update your expression." emacs-git;
  emacsNativeComp = builtins.trace "emacsNativeComp has been renamed to emacs-unstable, please update your expression." emacs-unstable;
  emacsPgtkGcc = builtins.trace "emacsPgtkGcc has been renamed to emacs-pgtk, please update your expression." self.emacs-pgtk;
  emacsPgtkNativeComp = builtins.trace "emacsPgtkNativeComp has been renamed to emacs-pgtk, please update your expression." self.emacs-pgtk;

  emacsGit = builtins.trace "emacsGit has been renamed to emacs-git, please update your expression." emacs-git;
  emacsUnstable = builtins.trace "emacsUnstable has been renamed to emacs-unstable, please update your expression." emacs-unstable;
  emacsPgtk = builtins.trace "emacsPgtk has been renamed to emacs-pgtk, please update your expression." self.emacs-pgtk;
  emacsUnstablePgtk = builtins.trace "emacsUnstablePgtk has been renamed to emacs-unstable-pgtk, please update your expression." emacs-unstable-pgtk;
  emacsGitNox = builtins.trace "emacsGitNox has been renamed to emacs-git-nox, please update your expression." emacs-git-nox;
  emacsUnstableNox = builtins.trace "emacsUnstableNox has been renamed to emacs-unstable-nox, please update your expression." emacs-unstable-nox;
}
