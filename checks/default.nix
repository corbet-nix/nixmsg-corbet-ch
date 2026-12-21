# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/default.nix
#
# EVAL-TIME checks for what modules/nixmsg.nix RENDERS -- the same `lib.evalModules` + stubbed
# option-surface technique nixarch's own checks/default.nix uses (see that file's own header): no
# real NixOS/system-manager evaluation, because what is under test is an option value, never
# whether a real host actually converges to it.
#
# WHERE THE INSTALLER'S OWN TESTS WENT. This suite used to also evaluate modules/flatpak-install.nix
# and assert on the `flatpak remote-add`/`install` lines it rendered. That file is nixflat's now,
# and so are those assertions -- nixflat's own checks/default.nix carries them, extended with the
# dedup and conflict cases that only exist once more than one catalogue feeds the same installer.
# Duplicating them here would test nixflat through nixmsg, which is exactly the per-catalogue
# duplication the extraction removed.
#
# WHAT REMAINS THIS REPO'S TO PROVE is the CONTRACT it hands nixflat: `flatpakApps` carrying id and
# remote TOGETHER, one remote resolved per APP rather than once per host. Threema's catalogue entry
# (../lib/catalogue.nix) names `ch.threema.threema-desktop`, which does not exist on Flathub at all
# (confirmed live -- see that file's own header); the real desktop client is only ever
# distributed from Threema GmbH's own repo. That is the fact the per-app shape exists for, and the
# threema fixtures below are what keep a future "just default everything to Flathub" simplification
# from passing.
#
# A SECOND BUG THIS SUITE EXISTS TO CATCH: modules/home.nix and modules/nixmsg.nix both used to
# resolve an autostart LAUNCH COMMAND from the catalogue's `repo`/`aur` PACKAGE name, silently
# assuming a package name is also its binary's name on $PATH. Proven false live:
# `pacman -Ql telegram-desktop` installs `/usr/bin/Telegram` (capital T), not
# `/usr/bin/telegram-desktop` -- the old command built cleanly and failed at runtime with no
# signal at eval time. The fixtures below pin telegram specifically (its catalogue entry's
# `repo`/`binary` values are deliberately DIFFERENT strings) so a regression back to
# `packageName`/`entry.repo` fails this suite immediately instead of waiting for another live
# autostart to silently do nothing.
{ pkgs }:
let
  lib = pkgs.lib;

  # Stub of the surface only NixOS/system-manager itself provides -- `systemd.services` opaque the
  # same way nixarch's own checks/default.nix stubs it (a single definition per key is all either
  # module here ever contributes), plus `assertions`, which modules/nixmsg.nix writes to
  # unconditionally (the autostart/workspacePin typo guard) even though this suite's fixtures never
  # trip it.
  systemSurfaceStub = { lib, ... }: {
    options = {
      systemd.services = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
      };
      assertions = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
      };
    };
  };

  evalMod =
    extraConfig:
    (lib.evalModules {
      modules = [
        systemSurfaceStub
        { _module.args.pkgs = pkgs; }
        ../modules/nixmsg.nix
        extraConfig
      ];
    }).config;

  check = name: ok: detail: { inherit name ok detail; };

  # Stub of the home-manager-only surface modules/home.nix writes to (`xdg.dataFile`/
  # `xdg.configFile`) -- same opaque-attrs technique as systemSurfaceStub above, needed because
  # home.nix is a home-manager module (a different option tree entirely from nixmsg.nix, which is
  # why it gets its own eval helper rather than reusing evalMod).
  homeSurfaceStub = { lib, ... }: {
    options = {
      xdg.dataFile = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
      };
      xdg.configFile = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
      };
      home.file = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
      };
      home.homeDirectory = lib.mkOption {
        type = lib.types.str;
        default = "/example";
      };
      home.activation = lib.mkOption {
        type = lib.types.attrsOf lib.types.attrs;
        default = { };
      };
      # `relocate` renders through home-manager's own mkOutOfStoreSymlink, which lives on
      # `config.lib.file` rather than in nixpkgs' lib. Stubbing it to the identity keeps the
      # rendered target readable as a plain path in the assertions below, so a check can state
      # the exact link target instead of matching a store path it cannot predict.
      lib = lib.mkOption {
        type = lib.types.attrs;
        default = {
          file.mkOutOfStoreSymlink = p: p;
        };
      };
    };
  };

  evalHomeMod =
    extraConfig:
    (lib.evalModules {
      modules = [
        homeSurfaceStub
        ../modules/home.nix
        extraConfig
      ];
    }).config;

  # Stub of the NixOS-only surface modules/nixos.nix writes to (`environment.systemPackages`,
  # `warnings`) plus `assertions` from modules/nixmsg.nix (which modules/nixos.nix imports).
  nixosSurfaceStub = { lib, ... }: {
    options = {
      environment.systemPackages = lib.mkOption {
        type = lib.types.listOf lib.types.anything;
        default = [ ];
      };
      warnings = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
      };
      assertions = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
      };
    };
  };

  # Pure stub pkgs for modules/nixos.nix checks: carries only the attributes exercised below so no
  # unfree nixpkgs derivations are forced, while omitting `discord` deliberately to exercise the
  # missing-attribute warning path.
  stubNixosPkgs = {
    signal-desktop = {
      name = "stub-signal-desktop";
    };
    telegram-desktop = {
      name = "stub-telegram-desktop";
    };
    mumble = {
      name = "stub-mumble";
    };
  };

  evalNixosMod =
    extraConfig:
    (lib.evalModules {
      modules = [
        nixosSurfaceStub
        { _module.args.pkgs = stubNixosPkgs; }
        ../modules/nixos.nix
        extraConfig
      ];
    }).config;

  # ── Fixture 1: ONLY a non-Flathub app declared (threema, pinned to its flatpak channel -- its
  # auto-resolution default is "aur", so channel has to be named explicitly to exercise this path).
  cfgThreemaOnly = evalMod {
    nixmsg.apps.threema = {
      enable = true;
      channel = "flatpak";
    };
  };

  # ── Fixture 2: ONLY a genuine Flathub app declared -- the unaffected case this fix must not
  # regress.
  cfgFlathubOnly = evalMod {
    nixmsg.apps.discord = {
      enable = true;
      channel = "flatpak";
    };
  };

  # ── Fixture 3: BOTH together -- the case that actually motivated this fix (a real host wanting
  # Threema's linked session alongside an ordinary Flathub app).
  cfgMixed = evalMod {
    nixmsg.apps.threema = {
      enable = true;
      channel = "flatpak";
    };
    nixmsg.apps.discord = {
      enable = true;
      channel = "flatpak";
    };
  };

  # ── Fixture 4: no flatpak-channel app declared at all -- the oneshot must stay a clean no-op,
  # same contract `lib.mkIf (apps != [ ])` already promised for the old `ids` list.
  cfgNoFlatpak = evalMod {
    nixmsg.apps.discord = {
      enable = true;
      channel = "repo";
    };
  };

  # ── Fixture 5: telegram autostart, system-plane (modules/nixmsg.nix) -- telegram's real
  # catalogue entry deliberately has repo="telegram-desktop" and binary="Telegram", two DIFFERENT
  # strings, so this fails loudly if startupCommands regresses to packageName/entry.repo.
  cfgAutostartTelegramSystem = evalMod {
    nixmsg.apps.telegram.enable = true;
    nixmsg.autostart = [ "telegram" ];
  };

  # ── Fixture 6: telegram autostart, home-manager plane (modules/home.nix) -- same regression
  # target, the actually-consumed launchCommand path (nixmsg.startupCommands above is never read
  # by anything else in this repo, but is fixed and checked anyway rather than left as a second,
  # unguarded copy of the same bug).
  cfgAutostartTelegramHome = evalHomeMod {
    nixmsg.home.autostart = [ "telegram" ];
  };

  cfgRelocate = evalHomeMod {
    nixmsg.home.relocate = [
      "telegram"
      "threema"
    ];
    nixmsg.home.relocateTo = "/example/msg";
  };

  # An app with more than one state directory (whatsapp keeps data and settings in two trees)
  # beside one with a single directory.
  cfgRelocateExtra = evalHomeMod {
    nixmsg.home.relocate = [
      "whatsapp"
      "telegram"
    ];
    nixmsg.home.relocateTo = "/example/msg";
  };

  # Client configuration, with the app relocated and not: the same declaration has to land in a
  # real directory either way (never inside the symlink a relocated app's state directory is).
  elementClientConfig = {
    default_server_config."m.homeserver".base_url = "https://matrix.example.org";
    sso_redirect_options.immediate = true;
  };

  cfgClientConfigRelocated = evalHomeMod {
    nixmsg.home.relocate = [ "element" ];
    nixmsg.home.relocateTo = "/example/msg";
    nixmsg.home.clientConfig.element = elementClientConfig;
  };

  cfgClientConfigPlain = evalHomeMod {
    nixmsg.home.clientConfig.element = elementClientConfig;
  };

  # teams-for-linux's typed options render through the same path, relocated or not
  cfgTeamsConfigRelocated = evalHomeMod {
    nixmsg.home.relocate = [ "teams" ];
    nixmsg.home.relocateTo = "/example/msg";
    nixmsg.home.teamsConfig = {
      enable = true;
      closeAppOnCross = true;
    };
  };

  # Shadowing desktop entries. `flags` replaces the researched defaults, so a host whose Electron
  # already picks Wayland itself (or whose flags live in the app's own flags file) can keep the
  # entry without them.
  cfgOverrideFlags = evalHomeMod {
    nixmsg.home.desktopOverride.element = {
      enable = true;
      flags = [ "--password-store=gnome-libsecret" ];
    };
    nixmsg.home.desktopOverride.signal = {
      enable = true;
      flags = [ ];
    };
    nixmsg.home.autostart = [
      "element"
      "signal"
    ];
  };

  cfgOverrideDefaults = evalHomeMod {
    nixmsg.home.desktopOverride.element.enable = true;
  };

  # two modules contributing to the same app's file are merged
  cfgClientConfigMerged = evalHomeMod {
    imports = [
      { nixmsg.home.clientConfig.element.default_device_display_name = "Element (example)"; }
      { nixmsg.home.clientConfig.element = elementClientConfig; }
    ];
  };

  # The activation step's text is evaluated against a placeholder base and run for real by the
  # `relocate-targets` check below.
  cfgRelocateTargets = evalHomeMod {
    nixmsg.home.relocate = [
      "telegram"
      "threema"
      "whatsapp"
    ];
    nixmsg.home.relocateTo = "@base@";
  };

  # ── Fixture 7: mumble (repo channel) autostart + workspace pin on BOTH
  # planes — proves the new catalogue entry's `binary`/`appId` fields are wired all the way
  # through the same mechanism telegram's fixtures above exercise, not just present in the table.
  # mumble's catalogue entry carries only a "repo" channel, so this also exercises archPackages.
  cfgMumbleSystem = evalMod {
    nixmsg.apps.mumble.enable = true;
    nixmsg.autostart = [ "mumble" ];
    nixmsg.workspacePin.apps = [ "mumble" ];
  };

  cfgMumbleHome = evalHomeMod {
    nixmsg.home.autostart = [ "mumble" ];
    nixmsg.home.workspacePin.apps = [ "mumble" ];
  };

  # An XWayland app (whatsapp/ZapZap) pinned beside a Wayland-native one (mumble). The two must
  # come out on SEPARATE lists: a compositor matches `app_id` and `class` with different criteria,
  # so a consumer that reads only `pinnedAppIds` silently never matches the XWayland window --
  # which is exactly the live bug that put this fixture here.
  cfgXwaylandPinHome = evalHomeMod {
    nixmsg.home.workspacePin.apps = [
      "whatsapp"
      "mumble"
    ];
  };

  # ── Fixture 8: teams on both `nixmsg.distro` answers (added alongside `archRepoOn`)
  # — the whole point of the mechanism is that this ONE catalogue entry resolves to a DIFFERENT
  # output list depending on the host, so both directions have to be evaluated, not just one.
  cfgTeamsArch = evalMod {
    nixmsg.apps.teams.enable = true;
    nixmsg.distro = "arch";
  };

  cfgTeamsCachyos = evalMod {
    nixmsg.apps.teams.enable = true;
    nixmsg.distro = "cachyos";
  };

  cfgTeamsDefaultDistro = evalMod {
    nixmsg.apps.teams.enable = true;
  };

  # A second aur-channel app with NO `archRepoOn` at all, evaluated on the same "cachyos" distro
  # that lifts teams -- proves the lift is scoped to the entry that names it, not a blanket "aur
  # channel on a cachyos host always means repo" rule.
  cfgThreemaCachyos = evalMod {
    nixmsg.apps.threema = {
      enable = true;
      channel = "aur";
    };
    nixmsg.distro = "cachyos";
  };

  # A relocated Flatpak (its sandbox is granted the relocation target) with one further bus name.
  cfgFlatpakGrant = evalHomeMod {
    nixmsg.home.channel.threema = "flatpak";
    nixmsg.home.relocate = [ "threema" ];
    nixmsg.home.relocateTo = "/example/msg";
    nixmsg.home.flatpakOverride.threema.busTalk = [ "org.kde.StatusNotifierWatcher" ];
  };

  # A Flatpak that is not relocated, with an explicit path.
  cfgFlatpakExplicit = evalHomeMod {
    nixmsg.home.channel.threema = "flatpak";
    nixmsg.home.flatpakOverride.threema.filesystems = [ "/data/shared" ];
  };

  # Apps left where they are, beside one that is relocated; and an app with two state trees
  # (mumble) relocated.
  cfgInPlace = evalHomeMod {
    nixmsg.home.relocate = [ "telegram" ];
    nixmsg.home.relocateTo = "/example/msg";
    nixmsg.home.inPlace = [
      "mumble"
      "zoom"
    ];
  };

  cfgRelocateMumble = evalHomeMod {
    nixmsg.home.relocate = [ "mumble" ];
    nixmsg.home.relocateTo = "/example/msg";
  };

  # Launcher flags files (`flagsFile`): signal's Arch wrapper reads
  # `$XDG_CONFIG_HOME/signal-desktop-flags.conf`; empty declares no file, and the file
  # coexists with the electronWaylandHint file.
  cfgFlagsFileOne = evalHomeMod {
    nixmsg.home.flagsFile.signal = [ "--password-store=gnome-libsecret" ];
  };

  cfgFlagsFileMulti = evalHomeMod {
    nixmsg.home.electronWaylandHint = false;
    nixmsg.home.flagsFile.signal = [
      "--password-store=gnome-libsecret"
      "--ozone-platform-hint=auto"
    ];
  };

  # NixOS backend (`modules/nixos.nix`): resolves non-flatpak selections into
  # `environment.systemPackages`, excludes flatpak-channel apps, and skips missing attributes
  # with a warning naming the missing attribute.
  cfgNixosEmpty = evalNixosMod { };

  cfgNixosSelected = evalNixosMod {
    nixmsg.apps.signal.enable = true;
    nixmsg.apps.telegram.enable = true;
  };

  cfgNixosFlatpakOnly = evalNixosMod {
    nixmsg.apps.threema = {
      enable = true;
      channel = "flatpak";
    };
  };

  cfgNixosMissingAttr = evalNixosMod {
    nixmsg.apps.discord.enable = true;
    nixmsg.apps.mumble.enable = true;
  };

  results = [
    # ── relocate: a Qt app and a Flatpak app both get a symlink at their OWN data path, which is
    #    the whole reason this is not desktopOverride.dataDir (Electron's --user-data-dir reaches
    #    neither of them) ──
    {
      name = "relocate/telegram-links-its-real-data-path";
      ok =
        (cfgRelocate.home.file.".local/share/TelegramDesktop" or null) != null
        && cfgRelocate.home.file.".local/share/TelegramDesktop".source == "/example/msg/telegram";
    }
    {
      name = "relocate/threema-flatpak-path-is-relocated-too";
      ok =
        (cfgRelocate.home.file.".var/app/ch.threema.threema-desktop" or null) != null
        && cfgRelocate.home.file.".var/app/ch.threema.threema-desktop".source == "/example/msg/threema";
    }
    {
      name = "relocate/unnamed-apps-are-left-alone";
      ok = !(cfgRelocate.home.file ? ".config/Signal");
    }

    # ── an app with more than one state directory gets one link per directory: the primary at
    #    `<app>`, each extra at `<app>.<name>`. The paths are the ones the app itself uses (ZapZap
    #    is a Qt application named `ZapZap`: data under XDG_DATA_HOME, settings under XDG_CONFIG_HOME),
    #    and the old lower-case path nothing reads must not come back ──
    (check "relocate/whatsapp-links-its-data-directory" (
      (cfgRelocateExtra.home.file.".local/share/ZapZap".source or null) == "/example/msg/whatsapp"
    ) "got: ${builtins.toJSON (builtins.attrNames cfgRelocateExtra.home.file)}")
    (check "relocate/whatsapp-links-its-settings-directory-as-a-second-leaf" (
      (cfgRelocateExtra.home.file.".config/ZapZap".source or null) == "/example/msg/whatsapp.config"
    ) "got: ${builtins.toJSON (builtins.attrNames cfgRelocateExtra.home.file)}")
    (check "relocate/the-old-lowercase-whatsapp-path-is-gone" (
      !(cfgRelocateExtra.home.file ? ".config/zapzap")
    ) "got: ${builtins.toJSON (builtins.attrNames cfgRelocateExtra.home.file)}")
    (check "relocate/a-single-directory-app-keeps-its-plain-leaf" (
      builtins.attrNames cfgRelocateExtra.home.file == [
        ".config/ZapZap"
        ".local/share/TelegramDesktop"
        ".local/share/ZapZap"
      ]
      && cfgRelocateExtra.home.file.".local/share/TelegramDesktop".source == "/example/msg/telegram"
    ) "got: ${builtins.toJSON (builtins.attrNames cfgRelocateExtra.home.file)}")

    # ── the directories the links point at are created, before the links: one activation step,
    #    ordered between the write boundary and the link generation, naming every leaf (the extra
    #    state directory of an app included); nothing at all when nothing is relocated ──
    (check "relocate/targets-are-created-before-the-links-are-written" (
      let
        step = cfgRelocateTargets.home.activation.nixmsgRelocateTargets or null;
      in
      step != null && step.after == [ "writeBoundary" ] && step.before == [ "linkGeneration" ]
    ) "got: ${builtins.toJSON (cfgRelocateTargets.home.activation or null)}")
    (check "relocate/targets-step-names-every-leaf"
      (lib.hasInfix "in telegram threema whatsapp whatsapp.config; do" cfgRelocateTargets.home.activation.nixmsgRelocateTargets.data)
      "got: ${cfgRelocateTargets.home.activation.nixmsgRelocateTargets.data}"
    )
    (check "relocate/no-step-when-nothing-is-relocated" (
      (evalHomeMod { nixmsg.home.autostart = [ "telegram" ]; }).home.activation == { }
    ) "got a step without any relocation")

    # ── a relocated Flatpak is granted its relocation target, as a per-user override file of its
    #    Flatpak id, and only its own leaves, not the directory that holds every messenger's data ──
    (check "flatpakOverride/a-relocated-flatpak-is-granted-its-own-leaf-and-the-named-bus-name" (
      cfgFlatpakGrant.xdg.dataFile."flatpak/overrides/ch.threema.threema-desktop".text
      == lib.concatStringsSep "\n" [
        "[Context]"
        "filesystems=/example/msg/threema;"
        ""
        "[Session Bus Policy]"
        "org.kde.StatusNotifierWatcher=talk"
        ""
      ]
    ) "got: ${builtins.toJSON cfgFlatpakGrant.xdg.dataFile}")
    (check "flatpakOverride/the-grant-does-not-reach-the-whole-relocation-directory" (
      !(lib.hasInfix "filesystems=/example/msg;"
        cfgFlatpakGrant.xdg.dataFile."flatpak/overrides/ch.threema.threema-desktop".text
      )
    ) "the grant named the directory holding every app's data")
    (check "flatpakOverride/a-relocated-app-that-is-not-a-flatpak-gets-no-file" (
      cfgRelocate.xdg.dataFile == { }
    ) "got: ${builtins.toJSON (builtins.attrNames cfgRelocate.xdg.dataFile)}")
    (check "flatpakOverride/explicit-paths-without-a-relocation" (
      cfgFlatpakExplicit.xdg.dataFile."flatpak/overrides/ch.threema.threema-desktop".text
      == lib.concatStringsSep "\n" [
        "[Context]"
        "filesystems=/data/shared;"
        ""
      ]
    ) "got: ${builtins.toJSON cfgFlatpakExplicit.xdg.dataFile}")
    (check "flatpakOverride/an-app-that-does-not-run-as-a-flatpak-is-refused" (
      !(builtins.tryEval (
        builtins.deepSeq
          (evalHomeMod { nixmsg.home.flatpakOverride.telegram.busTalk = [ "org.example.Name" ]; })
          .xdg.dataFile
          null
      )).success
    ) "an override for an app with no sandbox was accepted")
    (check "flatpakOverride/the-desktop-entries-are-still-written-beside-it" (
      builtins.attrNames
        (evalHomeMod {
          nixmsg.home.channel.threema = "flatpak";
          nixmsg.home.flatpakOverride.threema.busTalk = [ "org.example.Name" ];
          nixmsg.home.desktopOverride.element.enable = true;
        }).xdg.dataFile == [
        "applications/io.element.Element.desktop"
        "flatpak/overrides/ch.threema.threema-desktop"
      ]
    ) "the two sources of xdg.dataFile did not merge")

    # ── an app can be left where it is on purpose: nothing is linked or created for it, and
    #    naming it in both lists is refused ──
    (check "inPlace/links-and-creates-nothing" (
      builtins.attrNames cfgInPlace.home.file == [ ".local/share/TelegramDesktop" ]
      && lib.hasInfix "in telegram; do" cfgInPlace.home.activation.nixmsgRelocateTargets.data
    ) "got: ${builtins.toJSON (builtins.attrNames cfgInPlace.home.file)}")
    (check "inPlace/an-app-in-both-lists-is-refused" (
      !(builtins.tryEval (
        builtins.deepSeq
          (evalHomeMod {
            nixmsg.home.relocate = [ "mumble" ];
            nixmsg.home.relocateTo = "/example/msg";
            nixmsg.home.inPlace = [ "mumble" ];
          }).home.file
          null
      )).success
    ) "an app named in relocate and inPlace was accepted")
    (check "mumble/relocation-links-both-state-trees-as-two-leaves" (
      cfgRelocateMumble.home.file.".config/Mumble".source == "/example/msg/mumble"
      && cfgRelocateMumble.home.file.".local/share/Mumble".source == "/example/msg/mumble.data"
    ) "got: ${builtins.toJSON (builtins.attrNames cfgRelocateMumble.home.file)}")

    # ── desktop-entry overrides: the whole entry, byte for byte, because a shadowing entry that
    #    drops a field the upstream one carries (the window class a panel pairs windows by, the
    #    TryExec that hides it when the binary is gone) breaks something nothing here would notice ──
    (check "desktopOverride/element-entry-with-chosen-flags" (
      cfgOverrideFlags.xdg.dataFile."applications/io.element.Element.desktop".text
      == lib.concatStringsSep "\n" [
        "[Desktop Entry]"
        "Type=Application"
        "Name=Element"
        "Comment=Feature-rich client for Matrix"
        "Exec=/usr/bin/element-desktop --password-store=gnome-libsecret %u"
        "TryExec=/usr/bin/element-desktop"
        "Icon=io.element.Element"
        "Terminal=false"
        "Categories=Network;InstantMessaging;Chat;IRCClient;"
        "StartupWMClass=Element"
        "MimeType=x-scheme-handler/element;x-scheme-handler/io.element.desktop;"
        ""
      ]
    ) "got: ${cfgOverrideFlags.xdg.dataFile."applications/io.element.Element.desktop".text}")
    (check "desktopOverride/signal-entry-without-flags" (
      cfgOverrideFlags.xdg.dataFile."applications/signal.desktop".text == lib.concatStringsSep "\n" [
        "[Desktop Entry]"
        "Type=Application"
        "Name=Signal"
        "Comment=Signal - Private Messenger"
        "Exec=/usr/bin/signal-desktop -- %u"
        "TryExec=/usr/bin/signal-desktop"
        "Icon=signal-desktop"
        "Terminal=false"
        "Categories=Network;InstantMessaging;"
        "StartupWMClass=signal"
        "MimeType=x-scheme-handler/sgnl;x-scheme-handler/signalcaptcha;"
        "Keywords=sgnl;chat;im;messaging;messenger;security;private;"
        "X-GNOME-UsesNotifications=true"
        ""
      ]
    ) "got: ${cfgOverrideFlags.xdg.dataFile."applications/signal.desktop".text}")
    (check "desktopOverride/default-flags-are-the-researched-ones" (lib.hasInfix
      "Exec=/usr/bin/element-desktop --ozone-platform=wayland --password-store=gnome-libsecret %u\n"
      cfgOverrideDefaults.xdg.dataFile."applications/io.element.Element.desktop".text
    ) "got: ${cfgOverrideDefaults.xdg.dataFile."applications/io.element.Element.desktop".text}")
    (check "desktopOverride/autostart-uses-the-same-flags-as-the-entry" (
      cfgOverrideFlags.nixmsg.home.startupCommands == [
        "/usr/bin/element-desktop --password-store=gnome-libsecret"
        "/usr/bin/signal-desktop"
      ]
    ) "got: ${builtins.toJSON cfgOverrideFlags.nixmsg.home.startupCommands}")

    # ── client configuration: a JSON file in the app's state directory, declared where it works.
    #    Relocated, the file belongs in the directory the link points at; written behind the link
    #    home-manager would own both the link and a file inside what it points at ──
    (check "clientConfig/relocated-app-gets-its-file-in-the-real-directory" (
      (cfgClientConfigRelocated.home.file."msg/element/config.json".text or null)
      == builtins.toJSON elementClientConfig + "\n"
    ) "got: ${builtins.toJSON (builtins.attrNames cfgClientConfigRelocated.home.file)}")
    (check "clientConfig/nothing-is-declared-behind-the-relocation-link" (
      builtins.attrNames cfgClientConfigRelocated.home.file == [
        ".config/Element"
        "msg/element/config.json"
      ]
    ) "got: ${builtins.toJSON (builtins.attrNames cfgClientConfigRelocated.home.file)}")
    (check "clientConfig/unrelocated-app-gets-its-file-at-its-own-path" (
      builtins.attrNames cfgClientConfigPlain.home.file == [ ".config/Element/config.json" ]
      &&
        cfgClientConfigPlain.home.file.".config/Element/config.json".text
        == builtins.toJSON elementClientConfig + "\n"
    ) "got: ${builtins.toJSON (builtins.attrNames cfgClientConfigPlain.home.file)}")
    (check "clientConfig/empty-declares-no-file" (
      (evalHomeMod { nixmsg.home.autostart = [ "element" ]; }).home.file == { }
    ) "an empty clientConfig produced a file")
    (check "clientConfig/definitions-from-several-modules-are-merged" (
      builtins.fromJSON cfgClientConfigMerged.home.file.".config/Element/config.json".text
      == elementClientConfig // { default_device_display_name = "Element (example)"; }
    ) "got: ${cfgClientConfigMerged.home.file.".config/Element/config.json".text}")
    (check "teamsConfig/is-written-into-the-real-directory-when-teams-is-relocated" (
      builtins.attrNames cfgTeamsConfigRelocated.home.file == [
        ".config/teams-for-linux"
        "msg/teams/config.json"
      ]
      && !(cfgTeamsConfigRelocated.xdg.configFile ? "teams-for-linux/config.json")
      &&
        builtins.fromJSON cfgTeamsConfigRelocated.home.file."msg/teams/config.json".text == {
          trayIconEnabled = true;
          minimizeOnClose = true;
          closeAppOnCross = true;
          cacheManagement = {
            enabled = true;
            maxCacheSizeMB = 600;
          };
        }
    ) "got: ${builtins.toJSON (builtins.attrNames cfgTeamsConfigRelocated.home.file)}")
    (check "clientConfig/only-apps-whose-catalogue-entry-names-a-file-have-the-option" (
      builtins.attrNames (evalHomeMod { }).nixmsg.home.clientConfig == [
        "element"
        "teams"
      ]
    ) "signal keeps its database key in config.json and must not be offered")
    (check "clientConfig/a-relocation-target-outside-the-home-directory-is-refused" (
      !(builtins.tryEval (
        builtins.deepSeq
          (evalHomeMod {
            nixmsg.home.relocate = [ "element" ];
            nixmsg.home.relocateTo = "/elsewhere/msg";
            nixmsg.home.clientConfig.element = elementClientConfig;
          }).home.file
          null
      )).success
    ) "a file below a relocateTo outside $HOME was accepted")

    # ── nixmsg.flatpakApps carries id + remote TOGETHER, not just a bare id list ──
    (check "flatpakApps/threema-carries-its-own-remote" (
      cfgThreemaOnly.nixmsg.flatpakApps == [
        {
          id = "ch.threema.threema-desktop";
          remoteName = "threema-desktop";
          remoteUrl = "https://releases.threema.ch/flatpak/threema-desktop/";
          flatpakref = "https://releases.threema.ch/flatpak/threema-desktop/ch.threema.threema-desktop.flatpakref";
        }
      ]
    ) "got: ${builtins.toJSON cfgThreemaOnly.nixmsg.flatpakApps}")

    # The ref is not decoration: threema's remoteUrl is a bare ostree repo carrying no signing
    # key, so an installer given only the url produces a remote whose summary cannot be verified.
    (check "flatpakApps/a-non-flatpakrepo-remote-carries-its-flatpakref" (
      let
        a = builtins.head cfgThreemaOnly.nixmsg.flatpakApps;
      in
      a.flatpakref != null && !(lib.hasSuffix ".flatpakrepo" a.remoteUrl)
    ) "got: ${builtins.toJSON cfgThreemaOnly.nixmsg.flatpakApps}")

    (check "flatpakApps/discord-defaults-to-flathub" (
      cfgFlathubOnly.nixmsg.flatpakApps == [
        {
          id = "com.discordapp.Discord";
          remoteName = "flathub";
          remoteUrl = "https://flathub.org/repo/flathub.flatpakrepo";
          flatpakref = null;
        }
      ]
    ) "got: ${builtins.toJSON cfgFlathubOnly.nixmsg.flatpakApps}")

    # The other direction: a Flathub app needs no ref, because a .flatpakrepo url already carries
    # the key. A catalogue that emitted one for everything would be inventing URLs.
    (check "flatpakApps/a-flatpakrepo-remote-needs-no-ref" (
      let
        a = builtins.head cfgFlathubOnly.nixmsg.flatpakApps;
      in
      a.flatpakref == null && lib.hasSuffix ".flatpakrepo" a.remoteUrl
    ) "got: ${builtins.toJSON cfgFlathubOnly.nixmsg.flatpakApps}")

    # ── mixed selection: each app still carries ITS OWN remote, never the other's ──
    # The crossed-remote failure is nixflat's to prevent at install time, and its own suite proves
    # that end. What has to hold HERE is the input nixflat is handed: a selection containing both
    # a Flathub app and a non-Flathub one must not collapse to one remote for both, which is the
    # shape a bare-id list (or a remote resolved once per host rather than once per app) would
    # have produced.
    (check "flatpakApps/mixed-selection-keeps-each-app-on-its-own-remote" (
      cfgMixed.nixmsg.flatpakApps == [
        {
          id = "com.discordapp.Discord";
          remoteName = "flathub";
          remoteUrl = "https://flathub.org/repo/flathub.flatpakrepo";
          flatpakref = null;
        }
        {
          id = "ch.threema.threema-desktop";
          remoteName = "threema-desktop";
          remoteUrl = "https://releases.threema.ch/flatpak/threema-desktop/";
          flatpakref = "https://releases.threema.ch/flatpak/threema-desktop/ch.threema.threema-desktop.flatpakref";
        }
      ]
    ) "got: ${builtins.toJSON cfgMixed.nixmsg.flatpakApps}")

    # ── no flatpak-channel app declared: the output is empty, not a bare Flathub default ──
    # nixflat renders no unit at all for an empty list (its own `empty/unit-absent`), so this is
    # the whole of what nixmsg must guarantee for that case.
    (check "flatpakApps/empty-when-nothing-uses-the-flatpak-channel" (
      cfgNoFlatpak.nixmsg.flatpakApps == [ ]
    ) "got: ${builtins.toJSON cfgNoFlatpak.nixmsg.flatpakApps}")

    # ── autostart launch command uses the real binary, never the package name (system-plane) ──
    (check "startupCommands/system-plane-uses-binary-not-package-name" (
      cfgAutostartTelegramSystem.nixmsg.startupCommands == [ "Telegram" ]
    ) "got: ${builtins.toJSON cfgAutostartTelegramSystem.nixmsg.startupCommands}")

    (check "startupCommands/system-plane-does-not-fall-back-to-package-name" (
      !(builtins.elem "telegram-desktop" cfgAutostartTelegramSystem.nixmsg.startupCommands)
    ) "got: ${builtins.toJSON cfgAutostartTelegramSystem.nixmsg.startupCommands}")

    # ── same property, home-manager plane -- the launchCommand path autostart actually uses ──
    (check "startupCommands/home-plane-uses-binary-not-package-name" (
      cfgAutostartTelegramHome.nixmsg.home.startupCommands == [ "Telegram" ]
    ) "got: ${builtins.toJSON cfgAutostartTelegramHome.nixmsg.home.startupCommands}")

    (check "startupCommands/home-plane-does-not-fall-back-to-package-name" (
      !(builtins.elem "telegram-desktop" cfgAutostartTelegramHome.nixmsg.home.startupCommands)
    ) "got: ${builtins.toJSON cfgAutostartTelegramHome.nixmsg.home.startupCommands}")

    # ── mumble: new-entry non-vacuity, both planes ──
    (check "mumble/system-plane-archPackages-includes-the-repo-package" (
      cfgMumbleSystem.nixmsg.archPackages == [ "mumble" ]
    ) "got: ${builtins.toJSON cfgMumbleSystem.nixmsg.archPackages}")

    (check "mumble/system-plane-aurPackages-stays-empty" (
      cfgMumbleSystem.nixmsg.aurPackages == [ ]
    ) "mumble has no AUR channel -- got: ${builtins.toJSON cfgMumbleSystem.nixmsg.aurPackages}")

    (check "mumble/system-plane-autostart-uses-the-real-binary-not-mumble-overlay" (
      cfgMumbleSystem.nixmsg.startupCommands == [ "mumble" ]
    ) "got: ${builtins.toJSON cfgMumbleSystem.nixmsg.startupCommands}")

    (check "mumble/system-plane-workspace-pin-resolves-to-the-live-verified-app-id" (
      cfgMumbleSystem.nixmsg.pinnedAppIds == [ "info.mumble.Mumble" ]
    ) "got: ${builtins.toJSON cfgMumbleSystem.nixmsg.pinnedAppIds}")

    (check "mumble/home-plane-autostart-uses-the-real-binary" (
      cfgMumbleHome.nixmsg.home.startupCommands == [ "mumble" ]
    ) "got: ${builtins.toJSON cfgMumbleHome.nixmsg.home.startupCommands}")

    (check "mumble/home-plane-workspace-pin-resolves-to-the-live-verified-app-id" (
      cfgMumbleHome.nixmsg.home.pinnedAppIds == [ "info.mumble.Mumble" ]
    ) "got: ${builtins.toJSON cfgMumbleHome.nixmsg.home.pinnedAppIds}")

    # ── XWayland pins land on their OWN list (added after a live miss) ─────────────────────────
    # The regression these three guard: whatsapp's window is XWayland and has NO app_id at all, so
    # it can only ever be matched on WM_CLASS. If its class leaked into `pinnedAppIds`, a consumer
    # would emit `assign [app_id="^ZapZap$"]`, which matches nothing; if it were absent from both
    # lists, the app would simply never be pinned. Both failures are silent at build time.
    (check "xwayland-pin/class-does-not-leak-into-pinnedAppIds" (
      cfgXwaylandPinHome.nixmsg.home.pinnedAppIds == [
        "com.rtosta.zapzap"
        "info.mumble.Mumble"
      ]
    ) "got: ${builtins.toJSON cfgXwaylandPinHome.nixmsg.home.pinnedAppIds}")

    (check "xwayland-pin/only-the-xwayland-app-appears-in-pinnedX11Classes"
      (cfgXwaylandPinHome.nixmsg.home.pinnedX11Classes == [ "ZapZap" ])
      "a Wayland-native app must NOT gain a class entry -- got: ${builtins.toJSON cfgXwaylandPinHome.nixmsg.home.pinnedX11Classes}"
    )

    (check "xwayland-pin/a-pin-with-no-xwayland-app-yields-an-empty-class-list" (
      cfgMumbleHome.nixmsg.home.pinnedX11Classes == [ ]
    ) "got: ${builtins.toJSON cfgMumbleHome.nixmsg.home.pinnedX11Classes}")

    # ── archRepoOn/distro: teams-for-linux resolves via `pacman -Si` on a
    #    CachyOS host's OWN repo, is in NO upstream Arch repository, and IS in the AUR -- the
    #    same shape nixagent's claude-code entry pinned first. BOTH distro answers matter: the
    #    split is a property of the catalogue entry AND the host, so a check that only ever
    #    evaluated one distro would leave half the resolution untested ──
    (check "teams/is-aur-on-plain-arch-the-safe-floor-since-upstream-arch-packages-it-nowhere"
      (
        cfgTeamsArch.nixmsg.aurPackages == [ "teams-for-linux" ] && cfgTeamsArch.nixmsg.archPackages == [ ]
      )
      "got aurPackages=${builtins.toJSON cfgTeamsArch.nixmsg.aurPackages} archPackages=${builtins.toJSON cfgTeamsArch.nixmsg.archPackages}"
    )

    (check "teams/moves-to-the-pacman-list-on-a-distro-whose-own-repository-carries-it"
      (
        cfgTeamsCachyos.nixmsg.archPackages == [ "teams-for-linux" ]
        && cfgTeamsCachyos.nixmsg.aurPackages == [ ]
      )
      "got archPackages=${builtins.toJSON cfgTeamsCachyos.nixmsg.archPackages} aurPackages=${builtins.toJSON cfgTeamsCachyos.nixmsg.aurPackages}"
    )

    (check "teams/the-default-distro-is-the-recoverable-one-a-host-that-declares-nothing-gets-the-aur" (
      cfgTeamsDefaultDistro.nixmsg.aurPackages == [ "teams-for-linux" ]
      && cfgTeamsDefaultDistro.nixmsg.archPackages == [ ]
    ) "got: ${builtins.toJSON cfgTeamsDefaultDistro.nixmsg}")

    # ── launcher flags files: only entries naming a `flagsFile` get the option, empty
    #    declares no file, and the rendered file is one flag per line ──
    (check "flagsFile/only-signal-has-the-option" (
      builtins.attrNames (evalHomeMod { }).nixmsg.home.flagsFile == [ "signal" ]
    ) "got: ${builtins.toJSON (builtins.attrNames (evalHomeMod { }).nixmsg.home.flagsFile)}")
    (check "flagsFile/empty-by-default-declares-no-file" (
      !(evalHomeMod { }).xdg.configFile ? "signal-desktop-flags.conf"
    ) "got: ${builtins.toJSON (builtins.attrNames (evalHomeMod { }).xdg.configFile)}")
    (check "flagsFile/one-flag-renders-one-line-and-keeps-the-wayland-hint" (
      cfgFlagsFileOne.xdg.configFile."signal-desktop-flags.conf".text
      == "--password-store=gnome-libsecret\n"
      &&
        cfgFlagsFileOne.xdg.configFile."environment.d/electron-wayland.conf".text
        == "ELECTRON_OZONE_PLATFORM_HINT=auto\n"
    ) "got: ${builtins.toJSON (builtins.attrNames cfgFlagsFileOne.xdg.configFile)}")
    (check "flagsFile/two-flags-render-two-lines-and-nothing-else" (
      builtins.attrNames cfgFlagsFileMulti.xdg.configFile == [ "signal-desktop-flags.conf" ]
      &&
        cfgFlagsFileMulti.xdg.configFile."signal-desktop-flags.conf".text
        == "--password-store=gnome-libsecret\n--ozone-platform-hint=auto\n"
    ) "got: ${builtins.toJSON cfgFlagsFileMulti.xdg.configFile}")
    (check "flagsFile/an-empty-flag-is-refused" (
      !(builtins.tryEval (
        builtins.deepSeq (evalHomeMod { nixmsg.home.flagsFile.signal = [ "" ]; }).xdg.configFile null
      )).success
    ) "an empty flag was accepted")
    (check "flagsFile/a-multiline-flag-is-refused" (
      !(builtins.tryEval (
        builtins.deepSeq (evalHomeMod { nixmsg.home.flagsFile.signal = [ "--foo\n--bar" ]; }).xdg.configFile
          null
      )).success
    ) "a multiline flag was accepted")

    (check "teams/archRepoOn-is-scoped-to-the-entry-that-names-it-not-every-aur-app-on-that-distro"
      (
        cfgThreemaCachyos.nixmsg.aurPackages == [ "threema-desktop" ]
        && cfgThreemaCachyos.nixmsg.archPackages == [ ]
      )
      "threema-desktop carries no archRepoOn -- got aurPackages=${builtins.toJSON cfgThreemaCachyos.nixmsg.aurPackages} archPackages=${builtins.toJSON cfgThreemaCachyos.nixmsg.archPackages}"
    )

    # ── modules/nixos.nix: systemPackages resolution, Flatpak exclusion, missing-attr warning ──
    (check "nixos/empty-selection-installs-nothing-and-emits-no-warnings"
      (cfgNixosEmpty.environment.systemPackages == [ ] && cfgNixosEmpty.warnings == [ ])
      "got systemPackages=${builtins.toJSON cfgNixosEmpty.environment.systemPackages} warnings=${builtins.toJSON cfgNixosEmpty.warnings}"
    )
    (check "nixos/selected-non-flatpak-apps-resolve-into-systemPackages"
      (
        lib.sort (a: b: a < b) (map (p: p.name) cfgNixosSelected.environment.systemPackages) == [
          "stub-signal-desktop"
          "stub-telegram-desktop"
        ]
        && cfgNixosSelected.warnings == [ ]
      )
      "got systemPackages=${builtins.toJSON cfgNixosSelected.environment.systemPackages} warnings=${builtins.toJSON cfgNixosSelected.warnings}"
    )
    (check "nixos/flatpak-channel-apps-are-excluded-from-systemPackages"
      (cfgNixosFlatpakOnly.environment.systemPackages == [ ] && cfgNixosFlatpakOnly.warnings == [ ])
      "got systemPackages=${builtins.toJSON cfgNixosFlatpakOnly.environment.systemPackages} warnings=${builtins.toJSON cfgNixosFlatpakOnly.warnings}"
    )
    (check "nixos/missing-nixpkgs-attribute-is-skipped-with-warning"
      (
        map (p: p.name) cfgNixosMissingAttr.environment.systemPackages == [ "stub-mumble" ]
        && builtins.length cfgNixosMissingAttr.warnings == 1
        && lib.hasInfix "discord" (builtins.head cfgNixosMissingAttr.warnings)
      )
      "got systemPackages=${builtins.toJSON cfgNixosMissingAttr.environment.systemPackages} warnings=${builtins.toJSON cfgNixosMissingAttr.warnings}"
    )
  ];

  failed = builtins.filter (r: !r.ok) results;

  report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;

  eval-checks =
    if failed != [ ] then
      throw ''
        nixmsg eval-checks FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
        ${report}
      ''
    else
      # Depending on `passedCount` forces `results` (and every `check` assertion above), so the
      # checks genuinely run under `nix flake check` rather than merely being defined.
      pkgs.runCommand "nixmsg-eval-checks" { passedCount = toString (builtins.length results); } ''
        echo "all $passedCount nixmsg eval checks passed"
        touch $out
      '';
  # The activation step, RUN: against a scratch directory, with the two helpers it calls
  # (`run`, `warnEcho`) stubbed as home-manager defines them. What has to hold is that a missing
  # leaf appears owned by the invoking user with mode 0700, that a leaf which exists keeps its
  # mode and contents, that a dangling link at a leaf is left alone instead of aborting the whole
  # activation, that a second run changes nothing, and that a missing `relocateTo` is reported and
  # not created (a directory made in place of a mount would put the data on the wrong filesystem).
  relocate-targets =
    pkgs.runCommand "nixmsg-relocate-targets"
      {
        nativeBuildInputs = [
          pkgs.bash
          pkgs.coreutils
          pkgs.gnugrep
        ];
        step = pkgs.writeText "relocate-targets.sh" cfgRelocateTargets.home.activation.nixmsgRelocateTargets.data;
      }
      ''
        set -eu
        run() { "$@"; }
        warnEcho() { echo "warning: $*" >&2; }
        apply() { sed "s|@base@|$1|g" "$step" > step.sh; ( . ./step.sh ); }
        fail() { echo "relocate-targets: $*" >&2; exit 1; }

        # the base is missing: reported, nothing created
        apply "$PWD/absent" 2> err.txt
        grep -q "is not a directory" err.txt || fail "no report for a missing relocateTo"
        [ ! -e absent ] || fail "created a missing relocateTo"

        # the base exists; one leaf exists already (with content and a wider mode), one is a
        # dangling link
        mkdir base
        mkdir -m 0755 base/telegram
        echo keep > base/telegram/data
        ln -s "$PWD/nowhere" base/threema
        apply "$PWD/base"

        [ "$(stat -c %a base/telegram)" = 755 ] || fail "changed the mode of an existing leaf"
        [ "$(cat base/telegram/data)" = keep ] || fail "touched an existing leaf"
        [ -L base/threema ] && [ ! -e base/threema ] || fail "replaced a dangling link"
        for leaf in whatsapp whatsapp.config; do
          [ -d "base/$leaf" ] || fail "did not create $leaf"
          [ "$(stat -c %a "base/$leaf")" = 700 ] || fail "$leaf is not 0700"
          [ "$(stat -c %u "base/$leaf")" = "$(id -u)" ] || fail "$leaf is not owned by the invoking user"
        done

        # a second run changes nothing
        find base | sort > before.txt
        stat -c '%n %a %u' base/* | sort >> before.txt
        apply "$PWD/base"
        find base | sort > after.txt
        stat -c '%n %a %u' base/* | sort >> after.txt
        cmp before.txt after.txt || fail "a second run changed the tree"

        echo "all relocate-targets assertions passed"
        touch $out
      '';
in
{
  inherit eval-checks relocate-targets;
}
