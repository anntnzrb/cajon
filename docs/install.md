# Install Cajón

You need macOS 27.2 or later on Apple silicon, and Nix with flakes.

## 1. Create a signing certificate

macOS ties the permission to control windows to the signature of the app. Your own certificate gives every build the same signature. You create it once, and it is free.

1. Open **Keychain Access**.
2. Choose **Keychain Access > Certificate Assistant > Create a Certificate**.
3. Enter the name `cajon`. Choose **Self-Signed Root** as the identity type and **Code Signing** as the certificate type.
4. Choose **Create**.

## 2. Quit other window managers

Two window managers fight over the same windows. Cajón waits while it sees another one, such as AeroSpace or yabai. Stop the other one from starting at login too.

## 3. Install and start

Use one of the two ways. Both keep a signed copy in `~/Applications/Cajon.app`, start it at login, and start it again after a crash. macOS can ask for your password to use the certificate.

### With nix-darwin

Add the flake to your inputs:

```nix
inputs.cajon.url = "github:anntnzrb/cajon";
```

Then import the module and enable the service:

```nix
{ inputs, ... }:
{
  imports = [ inputs.cajon.darwinModules.default ];
  services.cajon.enable = true;
}
```

The module runs Cajón for `system.primaryUser` and adds the `cajon` command. It has two more options:

| Option | Default | Use |
| --- | --- | --- |
| `services.cajon.package` | The package of this flake | Run a fork with your own shortcuts and rules |
| `services.cajon.signingIdentity` | `"cajon"` | Use another certificate |

### Without nix-darwin

```bash
nix run github:anntnzrb/cajon#install
```

From a checkout, run `nix run .#install`. To use another certificate, set `CAJON_SIGN_IDENTITY` to its name.

## 4. Allow it to control windows

Open **System Settings > Privacy & Security**, then open **Accessibility**. From macOS 27.3, the setting is called **System & App Protection Override**. Turn on **Cajon**.

From macOS 27.3 you can allow only some apps. Cajón leaves the others alone, and `cajon doctor` lists the ones that refused.

## 5. Check it

```bash
~/Applications/Cajon.app/Contents/MacOS/cajon doctor
```

`"ok": true` means that it is ready. The menu bar shows the active workspace.

Without nix-darwin, link the program into a folder of your `PATH` to type only `cajon`:

```bash
ln -s ~/Applications/Cajon.app/Contents/MacOS/cajon ~/.local/bin/cajon
```

## Update

With nix-darwin, update the input and rebuild the system. Otherwise, run the install command again. The windows keep their workspaces. After a macOS update, run `cajon doctor`.

## Stop or remove

This stops it until the next login, and returns every window to the screen:

```bash
launchctl bootout gui/$(id -u)/io.github.anntnzrb.cajon  # installed with nix run
launchctl bootout gui/$(id -u)/org.nixos.cajon           # installed with nix-darwin
```

To remove it, first run that command and delete `~/Library/LaunchAgents/io.github.anntnzrb.cajon.plist`. With nix-darwin, disable the service and rebuild instead. Then delete:

- `~/Applications/Cajon.app`
- `~/Library/Application Support/Cajon`
- `~/Library/Logs/cajon.log`
