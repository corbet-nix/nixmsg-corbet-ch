# nixmsg

Messaging, both ends of it. On the host, `nixmsg` declares which messenger clients are installed,
which start with the session and which workspace they belong to. In the cluster, it declares which
messaging servers run and translates that declaration into the `nixk3s` app grammar. The two
planes are independent: the host module never renders a Kubernetes object, and the cluster module
never installs a client.

`nixmsg` is one repository in a family of independently usable `nix*` repositories, each owning one concern of
a NixOS fleet. It takes `nixidy` and `nixk3s` as flake inputs (the renderer and the app grammar the
cluster module defines into) and no sibling repository currently takes `nixmsg` as an input.

## Flake outputs

| Output | Value |
|---|---|
| `nixosModules.nixmsg` | `modules/nixmsg.nix` — platform-neutral options and computed lists |
| `nixosModules.default`, `nixosModules.install` | `modules/nixos.nix` — NixOS backend |
| `systemManagerModules.nixmsg`, `systemManagerModules.default` | `modules/nixmsg.nix` |
| `homeManagerModules.default`, `homeManagerModules.home` | `modules/home.nix` |
| `nixidyModules.nixmsg`, `nixidyModules.default` | `modules/cluster.nix` built with the `nixk3s` consumer factory |
| `lib.catalogue` | `lib/catalogue.nix` — the client catalogue |
| `lib.servers` | the `servers` attribute of `lib/servers.nix` — the server catalogue |
| `checks.x86_64-linux.eval-checks` | host-plane eval checks |
| `checks.x86_64-linux.relocate-targets` | runs the activation step that creates the relocated app directories |
| `checks.x86_64-linux.validate-nixpkgs-names` | every catalogue `nixpkgs` attribute resolves in the pinned nixpkgs |
| `checks.x86_64-linux.cluster-eval` | cluster-module resolution and refusal checks |
| `checks.x86_64-linux.cluster-render` | rendered-manifest checks for the greenfield example |
| `checks.x86_64-linux.cluster-adopted` | rendered-manifest checks for the adopted example |
| `formatter.x86_64-linux` | `nixfmt-rfc-style` |

Only `x86_64-linux` is declared. The host modules take `pkgs`, `config` and `lib` from the
evaluation that composes them; this flake's inputs are used by the checks and formatter only.

## The client catalogue

`lib/catalogue.nix` holds one entry per client: `discord`, `telegram`, `signal`, `element`, `teams`,
`threema`, `whatsapp`, `zoom`, `slack` and `mumble`. Each entry carries:

| Field | Meaning |
|---|---|
| `repo` | Official Arch repository package name, or `null` |
| `aur` | AUR package name, or `null` |
| `flatpak` | Flatpak application ID, or `null` |
| `flatpakRemote` | `null` for Flathub, otherwise an attribute set naming the remote (`name`, `url`, optional `flatpakref`) |
| `archRepoOn` | Arch derivatives whose own repository carries an otherwise-AUR-only name |
| `nixpkgs` | nixpkgs attribute name, or `null` |
| `binary` | Executable name on `$PATH` for the repo/AUR channels |
| `dataPath` | The app's primary state directory (session and message store), relative to `$HOME` |
| `extraDataPaths` | Optional attribute set of leaf name to path, for further state directories (an app may keep settings and data in different trees) |
| `clientConfigFile` | Optional name of a file in the primary state directory that the app reads as client configuration (not state it writes); only such apps get a `nixmsg.home.clientConfig.<app>` option |
| `flagsFile` | Optional name, relative to `$XDG_CONFIG_HOME`, of a flags file a distro's launcher wrapper reads for extra flags on every invocation; only such apps get a `nixmsg.home.flagsFile.<app>` option |
| `appId` | Wayland app-id of the running window |
| `x11Class` | X11 `WM_CLASS`, present only for apps whose window maps through XWayland |

A selected app resolves to a package name per channel, in preference order `repo` > `aur` >
`flatpak`, unless `channel` pins one. The catalogue is data only; it installs nothing.

## Options

### `nixmsg` — `modules/nixmsg.nix`

`nixmsg.apps.<app>` exists for each catalogue name listed above.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixmsg.apps.<app>.enable` | boolean | `false` | Whether this app is selected on the host |
| `nixmsg.apps.<app>.channel` | `null` or one of `"repo"`, `"aur"`, `"flatpak"` | `null` | Pins the install channel; `null` auto-resolves in `repo` > `aur` > `flatpak` order |
| `nixmsg.distro` | one of `"arch"`, `"cachyos"` | `"arch"` | Which Arch-family distribution the host runs; read only for `archRepoOn` resolution |
| `nixmsg.autostart` | list of catalogue names | `[]` | Enabled apps to start at session start |
| `nixmsg.workspacePin.workspace` | `null` or string | `null` | Named workspace to pin `workspacePin.apps` to |
| `nixmsg.workspacePin.apps` | list of catalogue names | `[]` | Enabled apps to pin to that workspace |
| `nixmsg.resolved` | list of attribute sets (read-only, internal) | — | Resolved catalogue entries for every enabled app |
| `nixmsg.archPackages` | list of strings (read-only) | — | Repo-channel package names, plus AUR-channel apps whose `archRepoOn` names `nixmsg.distro` |
| `nixmsg.aurPackages` | list of strings (read-only) | — | AUR-channel package names not claimed by `archPackages` |
| `nixmsg.flatpakApps` | list of attribute sets (read-only) | — | Flatpak-channel apps as `{ id, remoteName, remoteUrl, flatpakref }` |
| `nixmsg.nixosPackages` | list of strings (read-only, internal) | — | nixpkgs attribute names for non-Flatpak apps |
| `nixmsg.unavailableOnNixos` | list of strings (read-only) | — | Enabled non-Flatpak apps with no nixpkgs attribute |
| `nixmsg.appIds` | attribute set of strings (read-only) | — | App name to Wayland app-id for every enabled app |
| `nixmsg.pinnedAppIds` | list of strings (read-only) | — | App-ids for `workspacePin.apps` |
| `nixmsg.startupCommands` | list of strings (read-only, internal) | — | Launch commands for `autostart` |

Naming an app in `nixmsg.autostart` or `nixmsg.workspacePin.apps` that is not also enabled is an
assertion failure.

### `nixmsg.home` — `modules/home.nix`

Home-manager is a separate evaluation plane, so this module has its own `autostart` and
`workspacePin` selections rather than reading the system-plane options.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixmsg.home.autostart` | list of catalogue names | `[]` | Apps to launch at session start |
| `nixmsg.home.channel` | attribute set of `"repo"`, `"aur"`, `"flatpak"` | `{}` | Per-app channel override used to choose the launch command |
| `nixmsg.home.relocate` | list of catalogue names | `[]` | Apps whose state directories are reached through symlinks into `relocateTo`: `dataPath` as `<relocateTo>/<app>`, each `extraDataPaths` entry as `<relocateTo>/<app>.<name>`. A missing leaf is created (mode 0700) before the links are written, so a link never dangles; an existing one is left as it is. A relocated app that runs as a Flatpak is also granted its own leaves under `relocateTo`, as a per-user override file (see `flatpakOverride`) |
| `nixmsg.home.inPlace` | list of catalogue names | `[]` | Apps whose state stays where the app keeps it, on purpose: nothing is linked, created or granted for them. Naming an app here and in `relocate` is an error, so a move takes one explicit change |
| `nixmsg.home.relocateTo` | `null` or string | `null` | Directory holding relocated app data (example: `/data/msg`). It must exist; it is never created, since it is where a mount or dataset sits |
| `nixmsg.home.flatpakOverride.<app>.filesystems` | list of strings | `[]` | Further paths the app's sandbox may use (`flatpak override --filesystem`), written to `$XDG_DATA_HOME/flatpak/overrides/<flatpak id>` beside the relocation grant. Only for apps that run as a Flatpak; any other app is refused |
| `nixmsg.home.flatpakOverride.<app>.busTalk` | list of strings | `[]` | Session-bus names the sandbox may talk to (`flatpak override --talk-name`), in the same file |
| `nixmsg.home.workspacePin.workspace` | `null` or string | `null` | Named workspace to pin `workspacePin.apps` to |
| `nixmsg.home.workspacePin.apps` | list of catalogue names | `[]` | Apps to pin to that workspace |
| `nixmsg.home.startupCommands` | list of strings (read-only) | — | Launch commands for `autostart` |
| `nixmsg.home.pinnedAppIds` | list of strings (read-only) | — | Wayland app-ids for `workspacePin.apps` |
| `nixmsg.home.pinnedX11Classes` | list of strings (read-only) | — | X11 `WM_CLASS` values for pinned apps that map through XWayland |
| `nixmsg.home.clientConfig.<app>` | attribute set (JSON values) | `{}` | Client configuration rendered as JSON into the app's `clientConfigFile` inside its state directory; exists for `element` and `teams`. A relocated app's file is declared in the relocated directory (so `relocateTo` must be below the home directory); empty declares no file; definitions merge |
| `nixmsg.home.flagsFile.<app>` | list of strings | `[]` | Extra flags rendered one per line into `$XDG_CONFIG_HOME/<flagsFile>` for apps whose catalogue entry names one (currently `signal`); empty declares no file; definitions from several modules concatenate; every flag must be a non-empty single-line string |
| `nixmsg.home.desktopOverride.<app>.enable` | boolean | `false` | Whether to shadow the system `.desktop` file for that app |
| `nixmsg.home.desktopOverride.<app>.flags` | `null` or list of strings | `null` | Flags between the binary and its arguments, replacing the app's researched defaults (`[]` for none); the autostart command uses them too |
| `nixmsg.home.desktopOverride.<app>.dataDir` | `null` or string | `null` | Appended as `--user-data-dir=<path>`; Electron apps only |
| `nixmsg.home.electronWaylandHint` | boolean | `true` | Writes `~/.config/environment.d/electron-wayland.conf` with `ELECTRON_OZONE_PLATFORM_HINT=auto` |
| `nixmsg.home.teamsConfig.enable` | boolean | `false` | Whether to write `~/.config/teams-for-linux/config.json`, through `clientConfig.teams` (so into the relocated directory when `teams` is relocated) |
| `nixmsg.home.teamsConfig.trayIconEnabled` | boolean | `true` | `trayIconEnabled` in that config |
| `nixmsg.home.teamsConfig.minimizeOnClose` | boolean | `true` | `minimizeOnClose` in that config |
| `nixmsg.home.teamsConfig.closeAppOnCross` | boolean | `false` | `closeAppOnCross` in that config |
| `nixmsg.home.teamsConfig.maxCacheSizeMB` | `null` or integer | `600` | Cache cap; `null` disables the cap |

`nixmsg.home.desktopOverride.<app>` exists for the four catalogue entries that have override data:
`discord`, `signal`, `element` and `teams`.

### `nixmsg.servers` — `modules/cluster.nix`

`nixmsg.servers` is an attribute set keyed by a name of your choosing. `app` selects an entry from
`lib/servers.nix`; the available values are `mattermost` and `tuwunel`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixmsg.servers.<name>.app` | one of `"mattermost"`, `"tuwunel"` | required | Which catalogued server this workload is |
| `nixmsg.servers.<name>.version` | string | required | Version used as the image tag |
| `nixmsg.servers.<name>.enable` | boolean | `true` | Whether to render the workload |
| `nixmsg.servers.<name>.namespace` | string | required | Namespace the workload lands in |
| `nixmsg.servers.<name>.createNamespace` | boolean | `false` | Whether this workload anchors its namespace |
| `nixmsg.servers.<name>.project` | string | `nixmsg.clusterPlatform.project` | Delivery project the Application belongs to |
| `nixmsg.servers.<name>.slot` | `null` or unsigned integer | `null` | Position in the fleet's identity space |
| `nixmsg.servers.<name>.exposure` | one of `"internal"`, `"nb"`, `"public"` | `"internal"` | Reachability class |
| `nixmsg.servers.<name>.scaling` | one of `"always"`, `"scale-to-zero"` | `"always"` | Whether the workload may idle |
| `nixmsg.servers.<name>.adopt` | boolean | `false` | Render the Application with server-side apply and diff for pre-existing objects |
| `nixmsg.servers.<name>.identity` | `null` or string | `null` | Role name the workload runs as |
| `nixmsg.servers.<name>.helperImage` | `null` or string | `null` | Image used for preparation and database-wait steps |
| `nixmsg.servers.<name>.database` | `null` or `{ host, port }` | `null` | External SQL engine, for servers that do not run one |
| `nixmsg.servers.<name>.database.host` | string | required within `database` | DNS name of the engine |
| `nixmsg.servers.<name>.database.port` | port | required within `database` | Port the engine accepts connections on |
| `nixmsg.servers.<name>.state.<dir>.claim` | `null` or string | `null` | Existing PersistentVolumeClaim, by name |
| `nixmsg.servers.<name>.state.<dir>.hostPath` | `null` or string | `null` | Directory on the node |
| `nixmsg.servers.<name>.state.<dir>.secret` | `null` or string | `null` | Existing Secret, by name, for a projected credential |
| `nixmsg.servers.<name>.state.<dir>.key` | `null` or string | `null` | Key of that Secret to project |
| `nixmsg.servers.<name>.state.<dir>.owner.uid` | unsigned integer | required within `owner` | Numeric user id that must own the tree |
| `nixmsg.servers.<name>.state.<dir>.owner.gid` | unsigned integer | required within `owner` | Numeric group id that must own the tree |
| `nixmsg.servers.<name>.state.<dir>.path` | `null` or string | `null` | Where a projected credential lands inside the container |
| `nixmsg.servers.<name>.state.<dir>.volumeName` | `null` or string | `null` | Volume name to keep, for adopted objects |
| `nixmsg.servers.<name>.secrets.<name>.secret` | `null` or string | `null` | The Secret's own name; defaults to the local key |
| `nixmsg.servers.<name>.secrets.<name>.envFrom` | boolean | `false` | Load every key of the Secret into the environment |
| `nixmsg.servers.<name>.secrets.<name>.env` | attribute set of strings | `{}` | Individual keys bound to variables |
| `nixmsg.servers.<name>.env` | attribute set of strings | `{}` | Extra environment, merged over the catalogue's |
| `nixmsg.servers.<name>.args` | list of strings | `[]` | Arguments appended to the catalogue's |
| `nixmsg.servers.<name>.prestart.prepare.<dir>.name` | string | `"prepare-<dir>"` | Name of the ownership-fix init container |
| `nixmsg.servers.<name>.prestart.prepare.<dir>.mountPath` | string | `"/state"` | Where the helper mounts the tree while fixing ownership |
| `nixmsg.servers.<name>.prestart.databaseWait.name` | string | `"wait-for-database"` | Name of the database-wait init container |
| `nixmsg.servers.<name>.prestart.databaseWait.notice` | string without whitespace | `"waiting-for-database"` | Word echoed on each wait attempt |
| `nixmsg.servers.<name>.probeBudget.initialDelaySeconds` | `null` or unsigned integer | `null` | Overrides the catalogue's initial delay |
| `nixmsg.servers.<name>.probeBudget.periodSeconds` | `null` or positive integer | `null` | Overrides the catalogue's probe interval |
| `nixmsg.servers.<name>.probeBudget.failureThreshold` | `null` or positive integer | `null` | Overrides the catalogue's tolerated failures |
| `nixmsg.servers.<name>.probeBudget.timeoutSeconds` | `null` or positive integer | `null` | Overrides the catalogue's per-probe timeout |
| `nixmsg.servers.<name>.resources.cpuRequest` | `null` or quantity string | `null` | CPU request |
| `nixmsg.servers.<name>.resources.memoryRequest` | `null` or quantity string | `null` | Memory request |
| `nixmsg.servers.<name>.resources.cpuLimit` | `null` or quantity string | `null` | CPU limit |
| `nixmsg.servers.<name>.resources.memoryLimit` | `null` or quantity string | `null` | Memory limit |
| `nixmsg.servers.<name>.image` | `null` or string | `null` | Whole image reference, overriding repository and version |

The `nixk3s` consumer factory also declares `nixmsg.clusterPlatform.project` (whose default this
repository sets to `"chat"`) and `nixmsg.clusterPlatform.origin`.

## Usage

### NixOS host

```nix
{
  inputs.nixmsg.url = "git+https://git.corbet.ch/corbet-nix/nixmsg-corbet-ch.git?allRefs=1";

  outputs = { nixpkgs, nixmsg, ... }: {
    nixosConfigurations.host-a = nixpkgs.lib.nixosSystem {
      modules = [
        nixmsg.nixosModules.default
        {
          nixmsg.apps.signal.enable = true;
          nixmsg.apps.teams.enable = true;
          nixmsg.autostart = [ "signal" ];
          nixmsg.workspacePin = {
            workspace = "msg";
            apps = [ "signal" ];
          };
        }
      ];
    };
  };
}
```

On Arch-family hosts using system-manager, import `nixmsg.systemManagerModules.default` and hand
the published lists to the host's reconciler:

```nix
nixarch.packages.pacman = config.nixmsg.archPackages;
nixarch.packages.aur = config.nixmsg.aurPackages;
```

Flatpak apps are not installed by this repository. `nixmsg.flatpakApps` is inert until a consumer
passes it to an installer such as nixflat:

```nix
nixflat.apps = config.nixmsg.flatpakApps ++ config.nixoffice.flatpakApps;
```

### Home-manager

```nix
{
  imports = [ nixmsg.homeManagerModules.default ];

  nixmsg.home.autostart = [ "telegram" ];
  nixmsg.home.workspacePin = {
    workspace = "msg";
    apps = [ "telegram" ];
  };
  nixmsg.home.desktopOverride.signal.enable = true;

  # Client configuration the app reads at start, with the app's own key names.
  nixmsg.home.clientConfig.element = {
    default_server_config."m.homeserver".base_url = "https://matrix.example.org";
    sso_redirect_options.immediate = true;
  };

  # The consumer wires the resolved commands into the session startup contract.
  nixdesktop.startup = config.nixmsg.home.startupCommands;
}
```

### Cluster

The cluster module defines into `nixk3s.apps`, so both the app grammar and the module must be
composed into the nixidy environment.

```nix
nixidy.lib.mkEnv {
  inherit pkgs;
  modules = [
    nixk3s.nixidyModules.apps
    nixmsg.nixidyModules.default
    {
      nixidy.target.repository = "https://example.org/example-org/example-gitops.git";
      nixidy.target.branch = "main";

      nixmsg.servers.chat = {
        app = "mattermost";
        version = "10.0.0";
        namespace = "chat";
        createNamespace = true;
        exposure = "public";

        helperImage = "registry.example.org/example-tools@sha256:0000000000000000000000000000000000000000000000000000000000000000";
        database = { host = "example-database"; port = 5432; };
        state.data = {
          hostPath = "/srv/chat";
          owner = { uid = 2000; gid = 2000; };
        };
        secrets.chat-env.envFrom = true;

        resources = {
          cpuRequest = "200m";
          memoryRequest = "512Mi";
          memoryLimit = "2Gi";
        };
        probeBudget.failureThreshold = 24;
      };
    }
  ];
}
```

The module refuses, at evaluation time, a declaration that backs a directory the catalogue does not
list, leaves a listed directory unbacked, backs durable state with a Secret (or a projected
credential with a node path), omits a database the server needs, sets a required environment
variable nowhere, gives a probe budget to a server the catalogue does not probe, or sets
`scaling = "scale-to-zero"` on a server that may not idle.

## Integration with sibling repositories

`nixmsg` takes two family inputs in `flake.nix`:

| Input | Role |
|---|---|
| `nixk3s` | Provides the `nixk3s.apps` grammar and the `mkConsumerModule` factory used by `modules/cluster.nix`, and `nixk3s.nixidyModules.apps` for the checks |
| `nixidy` | The renderer the cluster checks evaluate against |

`nixpkgs` is also an input, used by the checks and formatter only.

No sibling `nix*` repository lists `nixmsg` as a flake input. Integration happens in the consumer's
configuration, which imports this flake's module outputs or reads its computed lists:

| Repository | Connection |
|---|---|
| nixarch | Consumer assigns `nixmsg.archPackages` and `nixmsg.aurPackages` to its pacman/AUR package options |
| nixflat | Consumer concatenates `nixmsg.flatpakApps` into `nixflat.apps` |
| nixdesktop | Consumer assigns `nixmsg.home.startupCommands` to `nixdesktop.startup` |
| nixk3s | Flake input; the cluster module defines workloads into `nixk3s.apps` |
| nixdev | Same catalogue-and-resolve pattern for CLI tooling; no code dependency |
| nixscroll | The consumer writes the resolved `pinnedAppIds`/`pinnedX11Classes` into its own window rules |

This repository declares no flake input on nixarch, nixflat, nixdesktop, nixscroll or nixdev.

## Repository layout

| Path | Purpose |
|---|---|
| `flake.nix` | Outputs and flake inputs |
| `modules/nixmsg.nix` | Host-plane options, channel resolution and computed package lists |
| `modules/nixos.nix` | NixOS backend: installs `nixmsg.nixosPackages` via `environment.systemPackages` |
| `modules/home.nix` | Home-manager: autostart, workspace pins, data relocation, `.desktop` overrides |
| `modules/cluster.nix` | Cluster translator built with the nixk3s consumer factory |
| `lib/catalogue.nix` | Client catalogue |
| `lib/servers.nix` | Server catalogue |
| `lib/desktop-overrides.nix` | `.desktop` entry data for the apps that need an override |
| `checks/default.nix` | Host-plane eval checks (`eval-checks`) and the relocation activation test (`relocate-targets`) |
| `checks/cluster-eval.nix` | Cluster resolution and refusal checks |
| `checks/cluster-render.nix` | Rendered-manifest checks for `examples/all` |
| `checks/cluster-adopted.nix` | Rendered-manifest checks for `examples/adopted` |
| `examples/all/values.nix` | Greenfield declaration of both servers |
| `examples/adopted/values.nix` | The same two servers re-declared against existing objects |
| `experiments/` | Open-question ledger and `validate-nixpkgs-names.nix` |
| `.ci/` | CI check selection and the shared cached runner |

## Checks and tests

The repository's tests are the flake's `checks` output, built by `nix flake check` on
`x86_64-linux`.

| Check | What it verifies |
|---|---|
| `eval-checks` | Evaluates `modules/nixmsg.nix`, `modules/nixos.nix`, and `modules/home.nix` with stubbed platform surfaces. Asserts that `flatpakApps` carries per-app remote data (Threema's own remote and `flatpakref` versus Flathub's), that an empty selection yields an empty list, that autostart commands use the real binary rather than the package name, that a relocated Flatpak is granted only its own leaves through the per-user override file, that `inPlace` links and creates nothing and cannot overlap `relocate`, that `clientConfig` lands in the real directory with the app relocated or not and is offered only to apps that name a client configuration file, that `flagsFile` is offered only to apps whose entry names a flags file, renders one flag per line only when non-empty, coexists with `electronWaylandHint`, and refuses empty or multiline flags, that mumble resolves through both planes, that XWayland classes stay out of `pinnedAppIds`, that `archRepoOn` moves `teams` between `archPackages` and `aurPackages` per `nixmsg.distro`, and that `modules/nixos.nix` resolves selected non-Flatpak apps into `environment.systemPackages`, excludes Flatpak-channel apps, and skips missing nixpkgs attributes with a warning |
| `relocate-targets` | Runs the activation step `nixmsg.home.relocate` renders, in a scratch directory with home-manager's `run` and `warnEcho` stubbed: a missing leaf is created owned by the invoking user with mode 0700, an existing leaf keeps its mode and contents, a dangling link at a leaf is left alone, a second run changes nothing, and a missing `relocateTo` is reported rather than created |
| `validate-nixpkgs-names` | Imports `experiments/validate-nixpkgs-names.nix` with this evaluation's pinned `pkgs` and fails evaluation if any non-null `nixpkgs` attribute in `lib/catalogue.nix` does not resolve; the build echoes the number checked (currently 10). Runs under the existing `native` selector, which builds every `checks.*` output |
| `cluster-eval` | Builds nixidy environments through the real `nixk3s.apps` grammar and checks both directions: the example surface renders, an empty surface renders nothing, catalogue values reach the app, and each documented guard refuses its own malformed declaration with the expected message. Also checks catalogue self-consistency and that unknown servers, missing versions and missing namespaces are type/required-option errors |
| `cluster-render` | Renders `examples/all/values.nix` and reads the manifests back with `yq`: ports, `Recreate` strategy, one replica, six mounts from one volume, `Directory` host-path type, single-key Secret projection, derived path variable, init-container order, probe values, empty resources, ClusterIP Services, and no adoption options |
| `cluster-adopted` | Renders `examples/adopted/values.nix` and verifies that adoption produces server-side apply and diff, that init-container names, helper mount path, wait notice, volume name and projected path survive, that resources and probe budgets land, and that nothing leaks into the server that answered nothing |

CI selects these through `.ci/ccid.toml`. The `verify` job runs the `native` and `list` checks on
pushes to the default branch and on pull requests; the `heavy` job runs `all-systems` on manual
dispatch only. Both are executed by `.ci/run-cached.sh` through the shared ccid runner.

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
