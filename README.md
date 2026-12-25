# dotbrew

Sets up a Mac with Homebrew and plain config files, for machines where Nix isn't an option. A brew-only sibling of [dotnix-starter](https://github.com/nigelng/dotnix-starter).

## Use

Install [Homebrew](https://brew.sh), then:

```sh
git clone https://github.com/nigelng/dotbrew ~/Workspaces/dotbrew
cd ~/Workspaces/dotbrew
./setup.sh --dry-run   # see what would change
./setup.sh
```

Run single steps with `./setup.sh brew dotfiles`; `./setup.sh --help` lists them. Re-running is safe: it only adds what is missing.

Keep the clone where it is, because the config files are links into it.

### By hand, once

1. 1Password: turn on **Settings → Developer → Use the SSH agent** and **Integrate with 1Password CLI**.
2. Run `claude` and `gh auth login` to sign in.
3. Log out and in for the keyboard and trackpad settings.

## What it won't do

- Uninstall or upgrade anything. Upgrade with `brew upgrade`.
- Touch apps that are already in `/Applications`, such as those installed by IT.
- Change hostname, firewall, OS updates, lock screen or browser policies. On a managed Mac those belong to IT.

Replaced files go to `~/.local/state/dotbrew/backup/`.

## Changing things

| What | Where |
| --- | --- |
| Packages, apps, fonts | `Brewfile` |
| Shared config | `home/`, which mirrors `$HOME` |
| Private or work-only shell lines | `~/.zshrc`, below the dotbrew line |
| Git name, email, signing key | `~/.gitconfig` |

This repo is public. Before editing it on a work machine, run `prek install` so each commit is checked for emails, home paths and keys, and list your employer's name and internal hosts in `.pii-denylist.local`, which git ignores.
