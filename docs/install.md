# Install cajon

You need macOS 27.2 or later on Apple silicon, and Nix with flakes.

## 1. Create a signing certificate

macOS ties the permission to control windows to the signature of the app. Your own certificate gives every build the same signature. You create it once, and it is free.

1. Open **Keychain Access**.
2. Choose **Keychain Access > Certificate Assistant > Create a Certificate**.
3. Enter the name `cajon`. Choose **Self-Signed Root** as the identity type and **Code Signing** as the certificate type.
4. Choose **Create**.

## 2. Quit other window managers

Two window managers fight over the same windows. cajon waits while it sees another one, such as AeroSpace or yabai. Stop the other one from starting at login too.

## 3. Install and start

Use one of the three ways, not two together. Each keeps a signed copy in `~/Applications/cajon.app`, starts it at login, and starts it again after a crash. macOS can ask for your password to use the certificate.

### With nix-darwin or Home Manager

Add the flake to your inputs:

```nix
inputs.cajon.url = "github:anntnzrb/cajon";
```

With nix-darwin, import this module and enable the service. cajon runs for `system.primaryUser`:

```nix
{ inputs, ... }:
{
  imports = [ inputs.cajon.darwinModules.default ];
  services.cajon.enable = true;
}
```

With Home Manager, alone or inside nix-darwin, do the same in the configuration of the user:

```nix
{ inputs, ... }:
{
  imports = [ inputs.cajon.homeModules.default ];
  services.cajon.enable = true;
}
```

`inputs` must be in the `specialArgs` of nix-darwin or in the `extraSpecialArgs` of Home Manager.

If you enable both, the build stops. Both add the `cajon` command and have the same options:

| Option | Default | Use |
| --- | --- | --- |
| `services.cajon.package` | The package of this flake | Run a fork with your own shortcuts and rules |
| `services.cajon.signingIdentity` | `"cajon"` | Use another certificate |

### Without a module

```bash
nix run github:anntnzrb/cajon#install
```

From a checkout, run `nix run .#install`. To use another certificate, set `CAJON_SIGN_IDENTITY` to its name.

## 4. Allow it to control windows

Open **System Settings > Privacy & Security**, then open **Accessibility**. From macOS 27.3, the setting is called **System & App Protection Override**. Turn on **cajon**.

From macOS 27.3 you can allow only some apps. cajon leaves the others alone, and `cajon doctor` lists the ones that refused.

## 5. Check it

```bash
~/Applications/cajon.app/Contents/MacOS/cajon doctor
```

`"ok": true` means that it is ready. The menu bar shows the active workspace.

Without a module, link the program into a folder of your `PATH` to type only `cajon`:

```bash
ln -s ~/Applications/cajon.app/Contents/MacOS/cajon ~/.local/bin/cajon
```

## Update

With a module, update the input and rebuild. Otherwise, run the install command again. The windows keep their workspaces. After a macOS update, run `cajon doctor`.

## Stop or remove

This stops it until the next login, and returns every window to the screen:

```bash
launchctl bootout gui/$(id -u)/org.nixos.cajon                   # nix-darwin
launchctl bootout gui/$(id -u)/org.nix-community.home.cajon      # Home Manager
launchctl bootout gui/$(id -u)/io.github.anntnzrb.cajon          # nix run
```

To remove it with a module, disable the service and rebuild. Without a module, run the last command and delete `~/Library/LaunchAgents/io.github.anntnzrb.cajon.plist`. Then delete:

- `~/Applications/cajon.app`
- `~/Library/Application Support/cajon`
- `~/Library/Logs/cajon.log`
