# dotbrew

Sets up a Mac with Homebrew and plain config files, for machines where Nix isn't an option. A brew-only sibling of [dotnix-starter](https://github.com/nigelng/dotnix-starter).

## Use

### 1. Checklist

`setup.sh` changes nothing until this list has passed once, except that it installs Homebrew and 1Password if you say yes. It checks what it can and asks about the rest.

- [ ] Your account is an admin, and GitHub is reachable.
- [ ] [Homebrew](https://brew.sh) is installed. If not, the script offers to install it. Answer no if your company provides its own.
- [ ] 1Password is installed and signed in. If it isn't installed, the script offers to install it with Homebrew and open it. Answer no if your company provides it.
- [ ] In 1Password, **Settings → Developer**: **Use the SSH agent** and **Integrate with 1Password CLI** are on.
- [ ] IT allows the apps in the `Brewfile`, personal config files, and Claude Code on work code. You know which Claude account to use, unless you run with `--skip-auth`.
- [ ] Your work email and SSH public key are ready to paste.

### 2. Run

```sh
git clone https://github.com/nigelng/dotbrew ~/Workspaces/dotbrew
cd ~/Workspaces/dotbrew
./setup.sh checklist
./setup.sh --dry-run   # see what would change
./setup.sh
```

Add `--skip-auth` to leave the GitLab and Claude sign-ins for later, for example `./setup.sh --skip-auth`. Everything else, including the Claude Code plugins, is still set up.

It asks for your git details at the start and your password for Touch ID near the end. Homebrew may also ask for it, for example to install Google Drive. Run single steps with `./setup.sh brew dotfiles`; `./setup.sh --help` lists them. A step installs the tools it needs if they are missing and in the `Brewfile`. A re-run adds missing packages and config links. It also applies the macOS preferences and default apps again, and may move Node 24 and Yarn to newer releases.

Keep the clone where it is, because the config files are links into it.

#### Shortcut

This clones the repo to `~/Workspaces/dotbrew`, or updates it there, then starts `setup.sh`, checklist included:

```sh
/bin/bash -c "$(curl -fsSL --proto '=https' --tlsv1.2 https://raw.githubusercontent.com/nigelng/dotbrew/main/install.sh)"
```

The shortcut runs code you haven't read, and some company security tools block that, so prefer the clone above on a managed Mac.

- An existing clone must be on `main`. If it has local changes, it is used as it is, without updating.
- Add `-- --skip-auth` at the end to leave the GitLab and Claude sign-ins for later.
- Add `-- --dry-run` at the end to preview. This needs Homebrew, and clones the repo if it isn't there yet, but never updates an existing clone.

### 3. Afterwards

Open Rex, run `claude` to sign in, then log out and in for the keyboard and trackpad settings.

Optional: setup ends by offering to sign in to GitLab with `glab`, which asks for your GitLab address. If you skipped it, run `./setup.sh gitlab`. Add your SSH public key to your GitLab profile for both authentication and signing, so your commits show as verified.

## Shortcuts

| Where | Keys | Does |
| --- | --- | --- |
| Rex | `cmd+shift+d` | Dev layout: lazygit, terminal and yazi floats |
| Rex | `cmd+shift+g` / `t` / `e` | Toggle lazygit / terminal / yazi |
| Rex | `cmd+shift+o`, or `browse` in zsh | Find files with previews |
| zsh | `lg`, `y` | lazygit, yazi; the shell follows to the folder you quit in |
| zsh | `ll`, `la`, `lla`, `lt` | eza listings: long, all, both, tree |
| zsh | `G…`, such as `Gws` | git aliases from zimfw; `G?` looks them up |
| zsh | `wo`, `cls`, `collect-garbage` | Go to `~/Workspaces`, clear the screen, remove Homebrew's old versions and cache |
| lazygit | `ctrl+v` | View the selected file |
| Neovim | `space g g`, `space -` | lazygit, yazi |

## Upgrade

```sh
./setup.sh upgrade
```

This updates the outdated packages in the `Brewfile`, adds any that are missing, and updates the yazi add-ons and nng-kit plugins. It never runs as part of a plain `./setup.sh`. Quit Claude Code first, because its own package may be replaced. Apps that update themselves, such as 1Password and Rex, are left to do so.

## What it won't do

- Uninstall anything, or upgrade Brewfile packages, yazi add-ons or nng-kit plugins unless you run `./setup.sh upgrade`. Node 24 and Yarn may move to newer releases on a re-run.
- Touch apps that are already in `/Applications`, such as those installed by IT.
- Change hostname, firewall, OS updates, lock screen or browser policies. On a managed Mac those belong to IT.

Replaced files go to `~/.local/state/dotbrew/backup/`.

## Changing things

| What | Where |
| --- | --- |
| Packages, apps, fonts | `Brewfile` (removing `git-delta` or `git-lfs` also requires updating `home/.config/git/config`) |
| Default apps for file types | `step_openwith` in `setup.sh` |
| Rex theme, font and layout | `config/rex-settings.tsv`. Only settings not yet set in Rex are written. To apply one again, run `defaults delete com.superlogical.rex <key>`, then `./setup.sh rex`. |
| Shared config | `home/`, which mirrors `$HOME` |
| Private or work-only shell lines | `~/.zshrc`, below the dotbrew line |
| Git name, email, signing key | `~/.gitconfig` |

This repo is public. Before editing it on a work machine, run `prek install` so each commit is checked for emails, home paths and keys, and list your employer's name and internal hosts in `.pii-denylist.local`, which git ignores.
