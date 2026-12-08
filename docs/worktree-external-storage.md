# External worktree storage

Orca and Herdr git worktrees on `dmitris-macbook-pro` live on the external OWC Envoy Ultra APFS volume (`17EE0606-3007-4185-B429-A99781BDCBE8`), mounted at `/Volumes/OWC Envoy Ultra`.
Primary repository clones remain on the internal SSD, while linked worktree checkouts are stored on the Thunderbolt drive to avoid filling internal storage.

## Directory layout and symlink contract

Worktree directories under `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/` are organized by tool:

- `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces` holds Orca-managed workspaces.
- `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees` holds Herdr-managed worktrees and worktree state directories.
- `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Treehouse` holds legacy Treehouse checkouts retained until explicitly pruned (9 merged and clean checkouts were pruned on 2026-12-09, while dirty, unpushed, recovery-archive, and nested-common-dir checkouts such as `firstmate-8bf1b0/6` remain retained).

Local home paths point to the external volume through symlinks:

- `~/orca/workspaces` -> `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces`
- `~/.herdr/worktrees` -> `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees`

In addition, `~/.config/herdr-app/settings.json` sets `worktrees.directory` to `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees` so new worktrees created from Herdr.app target the external SSD directly while existing CLI and TUI checkouts continue resolving through `~/.herdr/worktrees`.
The Orca CLI is linked at `~/.local/bin/orca` -> `/Applications/Orca.app/Contents/Resources/bin/orca` so `orca` commands resolve on PATH in interactive and non-interactive shells.

## Drive-safety rules

Quit **Orca.app** and close active terminals targeting `~/.herdr/worktrees` before ejecting or disconnecting the OWC Envoy Ultra SSD.
Verify with `lsof +D ~/orca/workspaces` and `lsof +D ~/.herdr/worktrees` that no process holds open file handles on the external worktree roots before unmount.
After an unexpected disconnect, confirm the volume mount, writable APFS status, and exact Volume UUID (`17EE0606-3007-4185-B429-A99781BDCBE8`) before relaunching Orca or opening Herdr worktrees.
Do not allow either tool to recreate empty replacement directories on the internal SSD when the external volume is absent.
Because primary clones live on the internal APFS volume and worktrees live on the external APFS volume, Git stores absolute `.git` file pointers across volumes and APFS copy-on-write cloning does not span volumes; keep both volumes mounted whenever running `git worktree` commands.
Do not delete legacy Treehouse checkouts or `.pre-owc-backup` rollback directories without explicit review and approval.

## Cross-machine topology

Both Macs communicate directly over Tailscale without network filesystems, so Git operations, package caches, and local agents run natively on `dmitris-macbook-pro` against the directly attached Thunderbolt SSD:

- **`dmitris-macbook-pro` (`100.79.210.23`):** OWC-backed Orca Remote Server and Herdr SSH host, with AC power configured to stay awake (`sleep 0`, `womp 1`, `tcpkeepalive 1`) and macOS Remote Login (SSH) enabled on port 22.
- **`yuris-macbook-pro` (`100.94.101.34`):** Under `ci-runner`, Orca Desktop is paired to `Dmitri Mac (OWC)` (`ws://100.79.210.23:6768`), and SSH/Herdr connect back via the `dmitri-herdr` host alias (`User dmitrijarkov`, dedicated `~/.ssh/id_ed25519_dmitri_herdr` key), registered in both `hc` (`dmitri-herdr`) and the `arena-worker` Herdr TUI (`Dmitri` -> remote session `arena`).
- **Reverse compute (existing):** `dmitris-macbook-pro` continues to access Yuri's machine through the `yuri-herdr` (`ci-runner`) worker relationship documented in [docs/herdr-worker.md](herdr-worker.md) and the saved Orca `Yuri` remote environment.

Never commit, log, or paste Orca Remote Server pairing links, SSH private keys, or authentication files into this repository.

## Verification commands

Check the external volume mount, UUID, and symlink targets on `dmitris-macbook-pro`:

```sh
diskutil info "/Volumes/OWC Envoy Ultra" | grep -E "Volume Name|File System|Volume UUID|Read-Only|Mount Point"
readlink ~/orca/workspaces ~/.herdr/worktrees
cat ~/.config/herdr-app/settings.json
```

Verify Git worktree resolution, Orca cleanup rules, and Tailscale reachability:

```sh
git -C ~/dev/arena/arena-crm worktree list
orca workspace cleanup preview
tailscale status
```

From `yuris-macbook-pro`, verify SSH and Herdr connectivity to `dmitris-macbook-pro`:

```sh
ssh dmitri-herdr 'readlink ~/.herdr/worktrees && hc --version'
```
