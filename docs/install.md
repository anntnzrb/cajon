# Install cajon

You need macOS 27.2 or later on Apple silicon. Choose one way, and do not mix them:

| Way | For whom | Needs |
| --- | --- | --- |
| [Homebrew](#homebrew) | Most people | Homebrew |
| [nix-darwin or Home Manager](#nix-darwin-or-home-manager) | A Mac that is already configured with Nix | A signing certificate |
| [nix run](#nix-run) | A build from the source, without a configuration | Nix with flakes and a signing certificate |

> [!IMPORTANT]
> First quit other window managers, and stop them from starting at login. Two of them fight over the same windows, so cajon waits while it sees another one, such as AeroSpace or yabai.

## Homebrew

```bash
brew install anntnzrb/tap/cajon
open -a cajon
```

Then [allow it to control windows](#allow-it-to-control-windows). From then on, cajon starts at login, and starts again after a crash.

Apple has not checked the app, because that needs a paid developer account. The cask removes the mark that makes macOS refuse such an app.

## nix-darwin or Home Manager

[Create a signing certificate](#create-a-signing-certificate) first.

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
| `services.cajon.package` | The package of this flake | Run your own build |
| `services.cajon.signingIdentity` | `"cajon"` | Use another certificate |
| `services.cajon.rules` | `{ }` | Choose the workspace for the new windows of an app |
| `services.cajon.shortcuts` | `{ }` | Add, change, or remove shortcuts |
| `services.cajon.init` | `null` | Start [a program](configuration.md#init) with cajon |
| `services.cajon.checkForUpdates` | `true` | [Ask GitHub once a day](configuration.md#updates) for a newer version, and say so in the menu |

#### Rules and shortcuts

```nix
services.cajon = {
  enable = true;
  rules = {
    "org.mozilla.firefox" = "web";
    "com.apple.mail" = "mail";
  };
  shortcuts = {
    "option+b" = "workspace web";
    "option+shift+b" = "send web";
    "option+return" = "run ~/bin/my-script";
    "option+tab" = null;
  };
};
```

They add to the standard shortcuts, and `null` removes one. `"run <line>"` starts a program in your home folder with `/bin/sh -c`, and cajon never waits for it. A mistake stops the build. `cajon state` shows the ID of each app, and `cajon guide` lists the keys.

When you set one of them, the module owns the settings. `cajon rule` and `cajon bind` still work, but only until the next restart or `cajon reload`, so you can try something before you write it down.

The module keeps a signed copy in `~/Applications/cajon.app`, and starts it at login. With Home Manager, `settings.json` and `init` are in `~/.config/cajon` or your `xdg.configHome`, and a change applies without a restart. nix-darwin has no files in your home folder, so its module gives cajon the ones in the Nix store.

#### Init

```nix
services.cajon.init = ''
  #!/bin/sh
  cajon rule org.mozilla.firefox web
'';
```

The first line chooses the language. [Configuration](configuration.md#init) explains what `init` can do.

## nix run

[Create a signing certificate](#create-a-signing-certificate) first. Then build, sign, and open the app:

```bash
nix run github:anntnzrb/cajon#install
```

The app goes to `~/Applications/cajon.app`, and starts at login. To use another certificate, set `CAJON_SIGN_IDENTITY` to its name.

To type only `cajon`, link the program into a folder of your `PATH`:

```bash
ln -s ~/Applications/cajon.app/Contents/MacOS/cajon ~/.local/bin/cajon
```

### Try it without installing

This runs cajon until you press <kbd>⌃</kbd> <kbd>C</kbd> (Control and C), and then returns every window:

```bash
nix run github:anntnzrb/cajon -- run
```

macOS ties the permission to the terminal here, so every program in that terminal can control windows while it is allowed. The settings stay in `~/.config/cajon`, and the state and the journal stay in `~/Library/Application Support/cajon`.

## Allow it to control windows

This is the only permission that cajon needs. If you allowed it before an update of cajon or of macOS, it stays, so skip this part.

On macOS 27.2, macOS asks when cajon starts. Open **System Settings > Privacy & Security > Device Control and Data Access**, and turn on **cajon**.

From macOS 27.3, macOS does not ask, so cajon opens a window with the steps. It closes by itself when they are done. To see it again, open cajon again, or choose **Show the Steps…** in its menu.

1. Choose **Open System Settings** in that window. It opens **Privacy & Security > System & App Protection Override**.
2. Click **+**, and choose **cajon**. It is under **Recently Requested**, or in the folder with your apps.
3. Choose **Override System Protections**. With **Choose Apps**, cajon leaves every app alone that you do not add, and `cajon doctor` lists the ones that refused.
4. Read the warnings, and confirm each one. They describe what macOS allows any app with this permission. [How it works](design.md) says what cajon does.
5. Choose **Allow System & App Protection Override**, and enter your password.

Then check it:

```bash
cajon doctor
```

`cajon works` means that it is ready. The menu bar shows the workspace of each display.

## Create a signing certificate

Only the ways with Nix need one. macOS ties the permission to control windows to the signature of the app. Your own certificate gives every build the same signature. You create it once, and it is free.

1. Open **Keychain Access**.
2. Choose **Keychain Access > Certificate Assistant > Create a Certificate**.
3. Enter the name `cajon`. Choose **Self-Signed Root** as the identity type and **Code Signing** as the certificate type.
4. Turn on **Let me override defaults**, and choose **Continue**.
5. Enter `7300` as the validity period in days, which is 20 years. The default is one year, and a new certificate means that you have to allow cajon again.
6. Keep the other defaults until the certificate is created.

The first time that cajon is signed, macOS asks for the password of your keychain. Choose **Always Allow**, so that updates do not ask again.

## Update

| Way | Command |
| --- | --- |
| Homebrew | `brew upgrade cajon` |
| nix-darwin or Home Manager | Update the input and rebuild |
| nix run | Run the install command again |

The windows keep their workspaces, and the permission stays. If cajon was not running during the update, open it once. After a macOS update, run `cajon doctor`.

## Quit

Choose **Quit** in the menu bar. Every window returns to the screen. cajon starts again at the next login, or when you open the app.

To stop it from starting at login, turn it off in **System Settings > General > Login Items & Extensions**.

## Remove

cajon returns every window before it quits.

| Way | Command |
| --- | --- |
| Homebrew | `brew uninstall --zap cajon` |
| nix-darwin or Home Manager | Disable the service and rebuild, then run `nix run github:anntnzrb/cajon#uninstall` |
| nix run | `nix run github:anntnzrb/cajon#uninstall` |

This removes the app, its login item, its permission, its state, and its log. Your folder `~/.config/cajon` goes to the Trash, because it can have programs that you wrote. Without `--zap`, Homebrew removes only the app, so the next install continues where you stopped. If you want to delete the app by hand, quit it and run `cajon unregister` first.

A certificate, or a link that you made for the `cajon` command, stays, so delete it yourself.

## Problems

| What you see | What to do |
| --- | --- |
| Anything strange | Run `cajon doctor`. It says what is wrong and how to fix it |
| cajon is turned on in System Settings, and still asks for the permission | The entry is from a copy with another signature. In the same list of System Settings, select cajon and click **−**. Then [allow it](#allow-it-to-control-windows) again |
| macOS runs cajon from a temporary folder | Move the app to the Applications folder in Finder, and open it again. This happens only with a copy that you downloaded without Homebrew |
| cajon is still in the list after you removed it | Select it there and click **−** |
| <kbd>⌥</kbd> (Option) and a number no longer types a character, such as `@` on a Spanish keyboard | Use other shortcuts, for example with `cajon bind option+2 --remove` |
| A window is stuck in a corner after you removed cajon | Quit and reopen that app |
| The other window manager and cajon both run | Quit one of them. cajon continues when the other one quits, at once or within about 5 seconds |
