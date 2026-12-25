# dotbrew

Sets up a Mac with Homebrew and plain config files, for machines where Nix isn't an option. A brew-only sibling of [dotnix-starter](https://github.com/nigelng/dotnix-starter).

## Use

### 1. Checklist

`setup.sh` changes nothing until this list has passed once. It checks what it can and asks about the rest.

- [ ] Your account is an admin, and GitHub is reachable.
- [ ] [Homebrew](https://brew.sh) is installed. If not, the script offers to install it. Answer no if your company provides its own.
- [ ] 1Password is installed (`brew install --cask 1password`) and signed in.
- [ ] In 1Password, **Settings → Developer**: **Use the SSH agent** and **Integrate with 1Password CLI** are on.
- [ ] IT allows the apps in the `Brewfile`, personal config files, and Claude Code on work code. You know which Claude account to use.
- [ ] Your work email and SSH public key are ready to paste.

### 2. Run

```sh
git clone https://github.com/nigelng/dotbrew ~/Workspaces/dotbrew
cd ~/Workspaces/dotbrew
./setup.sh checklist
./setup.sh --dry-run   # see what would change
./setup.sh
```

It asks for your git details at the start and your password for Touch ID at the end. Run single steps with `./setup.sh brew dotfiles`; `./setup.sh --help` lists them. Re-running is safe: it only adds what is missing.

Keep the clone where it is, because the config files are links into it.

#### Shortcut

This clones the repo to `~/Workspaces/dotbrew`, or updates it there, then starts `setup.sh`, checklist included:

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/nigelng/dotbrew/main/install.sh)"
```

Add `-- --dry-run` at the end to preview. It runs code you haven't read, and some company security tools block that, so prefer the clone above on a managed Mac.

### 3. Afterwards

Open Rex, run `claude` and `gh auth login` to sign in, then log out and in for the keyboard and trackpad settings.

## Shortcuts

| Where | Keys | Does |
| --- | --- | --- |
| Rex | `cmd+shift+d` | Dev layout: lazygit, terminal and yazi floats |
| Rex | `cmd+shift+g` / `t` / `e` | Toggle lazygit / terminal / yazi |
| Rex | `cmd+shift+o`, or `browse` in zsh | Find files with previews |
| lazygit | `ctrl+v` | View the selected file |
| Neovim | `space g g`, `space -` | lazygit, yazi |

## Upgrade

```sh
./setup.sh upgrade
```

This updates the outdated packages in the `Brewfile`, adds any that are missing, and updates the yazi add-ons and nng-kit plugins. It never runs as part of a plain `./setup.sh`. Quit Claude Code first, because its own package may be replaced. Apps that update themselves, such as 1Password and Rex, are left to do so.

## What it won't do

- Uninstall anything, or upgrade anything unless you run `./setup.sh upgrade`.
- Touch apps that are already in `/Applications`, such as those installed by IT.
- Change hostname, firewall, OS updates, lock screen or browser policies. On a managed Mac those belong to IT.

Replaced files go to `~/.local/state/dotbrew/backup/`.

## Changing things

| What | Where |
| --- | --- |
| Packages, apps, fonts | `Brewfile` |
| Default apps for file types | `step_openwith` in `setup.sh` |
| Rex theme, font and layout | `config/rex-settings.tsv` |
| Shared config | `home/`, which mirrors `$HOME` |
| Private or work-only shell lines | `~/.zshrc`, below the dotbrew line |
| Git name, email, signing key | `~/.gitconfig` |

This repo is public. Before editing it on a work machine, run `prek install` so each commit is checked for emails, home paths and keys, and list your employer's name and internal hosts in `.pii-denylist.local`, which git ignores.
