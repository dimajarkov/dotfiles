# OWC Envoy Ultra Worktree Migration & Cross-Machine Access Plan

**Goal:** Move all **Orca** and **Herdr** git worktrees onto `/Volumes/OWC Envoy Ultra`, retire day-to-day reliance on Treehouse for new worktrees, enable reliable cross-machine access between `dmitris-macbook-pro` (`100.79.210.23`) and `yuris-macbook-pro` (`100.94.101.34`) at all times, and document the arrangement in `dotfiles`.

---

## Ownership Matrix: What the Agent Can Do vs. What You Must Do

| Step | Agent can execute | Requires you (human) |
| --- | --- | --- |
| Phase 0: Audit worktrees, dirty state, disk space, Tailscale | Yes (all read-only checks) | Decide what to keep vs. prune |
| Phase 1 & 2: Copy directories, swap symlinks, run `git worktree` verification | Yes (after you quit Orca/Herdr) | Quit Orca & Herdr cleanly before swap; reopen to verify GUI |
| Phase 3: Orca Remote Server pairing | Can verify CLI/Tailscale & guide exact clicks | Click **Share this computer** on Dmitri's Mac, copy private access link, paste on Yuri's Mac |
| Phase 4: Herdr cross-machine SSH/daemon access | Can verify local SSH/Herdr & draft SSH config snippet | Enable macOS Remote Login (if off) and add/test SSH key on Yuri's Mac |
| Phase 5: Orca cleanup rules, `orca.yaml`, Treehouse retirement | Can run `cleanup preview`, draft `orca.yaml`, audit Treehouse branches | Enable cleanup rules in Orca Settings; approve any deletion of old Treehouse checkouts |
| Phase 6: Dotfiles documentation | Yes (write `docs/worktree-external-storage.md` + cross-links) | Review & commit/push when ready |

---

## Target Architecture

```text
yuris-macbook-pro (100.94.101.34)             dmitris-macbook-pro (100.79.210.23)
┌─────────────────────────────────┐           ┌────────────────────────────────────────────┐
│ Orca Desktop (Client)           │──Tailscale──▶ Orca Desktop (Remote Orca Server)        │
│ Herdr Client / SSH              │──Tailscale──▶ Herdr Daemon (hc)                        │
└─────────────────────────────────┘           │                                            │
                                              │  ~/orca/workspaces   ──symlink──┐          │
                                              │  ~/.herdr/worktrees  ──symlink──┤          │
                                              └─────────────────────────────────┼──────────┘
                                                                                ▼
                                              /Volumes/OWC Envoy Ultra/20_PROJECTS/Development/
                                                ├── Orca/workspaces/
                                                ├── Herdr/worktrees/
                                                └── Treehouse/  (legacy, retired in Phase 5)
```

**Why this layout works:**
- **Single source of truth on disk:** Both Orca and Herdr always write worktrees to the OWC Envoy Ultra SSD, regardless of which Mac you are sitting at.
- **No slow network filesystems:** Git, `node_modules`, and agents run locally on `dmitris-macbook-pro` against the directly attached Thunderbolt SSD; `yuris-macbook-pro` streams only UI/terminal state over Tailscale.
- **Optional reverse compute:** You can still pair `yuris-macbook-pro` as a *second* Orca server (or keep using `yuri-herdr`) whenever you want Yuri's CPU/RAM — those workspaces simply live on Yuri's internal disk and are kept tidy by Orca Workspace Cleanup.

---

## Phase 0 — Pre-flight Audit & Safety Check (Agent)

Before moving any directories, capture ground truth so nothing is lost.

1. Verify `/Volumes/OWC Envoy Ultra` is mounted, writable, APFS, and has ample free space:
   ```sh
   df -h "/Volumes/OWC Envoy Ultra"
   diskutil info "/Volumes/OWC Envoy Ultra" | grep -E "Volume Name|File System|Volume UUID|Read-Only"
   ```
2. Inventory existing Orca and Herdr worktrees and check for uncommitted changes or unpushed commits:
   ```sh
   ls -la ~/orca/workspaces ~/.herdr/worktrees
   git -C /Users/dmitrijarkov/dev/arena/arena-crm worktree list
   ```
3. Check for live processes holding open handles inside `~/orca/workspaces` or `~/.herdr/worktrees`:
   ```sh
   lsof +D ~/orca/workspaces 2>/dev/null | head -n 30
   lsof +D ~/.herdr/worktrees 2>/dev/null | head -n 30
   ```
4. Verify Tailscale reachability between both Macs:
   ```sh
   tailscale status
   tailscale ping -c 3 yuris-macbook-pro
   ```

**Phase 0 Exit Criteria:**
- [x] OWC Envoy Ultra is mounted, writable APFS, and volume UUID is recorded (`17EE0606-3007-4185-B429-A99781BDCBE8`).
- [x] Full inventory of `~/orca/workspaces` and `~/.herdr/worktrees` is captured.
- [x] Tailscale reports both `dmitris-macbook-pro` and `yuris-macbook-pro` online and pingable.

---

## Phase 1 — Migrate Orca Workspaces to OWC Envoy Ultra (Human quit + Agent move)

1. **(You)** Quit **Orca.app** completely (`Cmd-Q`) and confirm no `orca` / `orcad` processes are running.
2. **(Agent)** Create the destination directory on the OWC SSD and copy existing workspaces preserving permissions, symlinks, and timestamps:
   ```sh
   mkdir -p "/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca"
   rsync -aH ~/orca/workspaces/ "/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces/"
   ```
3. **(Agent)** Keep a reversible backup of the original folder, then replace `~/orca/workspaces` with a symlink:
   ```sh
   mv ~/orca/workspaces ~/orca/workspaces.pre-owc-backup
   ln -s "/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces" ~/orca/workspaces
   ```
4. **(Agent)** Verify every Orca git worktree resolves cleanly through the symlink:
   ```sh
   readlink ~/orca/workspaces
   git -C ~/orca/workspaces/arena-crm/pipefish status -sb
   ```
5. **(You)** Reopen **Orca.app**, open an existing worktree (e.g. `pipefish`), and create one quick throwaway worktree (then delete it) to confirm new worktrees physically land under `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces/`.
6. **(Agent, after verification)** Remove `~/orca/workspaces.pre-owc-backup` to reclaim internal SSD space.

**Rollback (if anything fails before step 6):** Quit Orca, `rm ~/orca/workspaces && mv ~/orca/workspaces.pre-owc-backup ~/orca/workspaces`.

**Phase 1 Exit Criteria:**
- [x] `~/orca/workspaces` is a symlink pointing to `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces`.
- [x] Existing Orca worktrees open in Orca with clean Git & Source Control status (`docs/docs`, `svetka-cakes/flatworm` verified via `orca worktree list --json` and `git status -sb`).
- [x] A newly created Orca worktree is verified on disk under `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces/` (`docs/owc-migration-smoke` verified on `/dev/disk5s1` and cleanly removed).
- [x] `~/orca/workspaces.pre-owc-backup` is removed after verification.

---

## Phase 2 — Migrate Herdr Worktrees to OWC Envoy Ultra (Human quit + Agent move)

> **Native Herdr.app setting:** `herdr-app` supports `worktrees.directory` in `~/.config/herdr-app/settings.json` (e.g. `{"worktrees":{"directory":"/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees"}}`), which sets the destination for new worktrees created from the Herdr.app UI (default: `~/.herdr/worktrees`). Setting `worktrees.directory` **and** symlinking `~/.herdr/worktrees` ensures both new UI worktrees and existing/CLI checkouts live on the OWC SSD.

1. **(You)** Close active local Herdr terminals/panes targeting `~/.herdr/worktrees` and quit **Herdr.app** (confirm no `hc` / agent process holds files in `~/.herdr/worktrees`).
2. **(Agent)** Copy `~/.herdr/worktrees` to the OWC SSD:
   ```sh
   mkdir -p "/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr"
   rsync -aH ~/.herdr/worktrees/ "/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees/"
   ```
3. **(Agent)** Swap in the symlink with a reversible backup and set `worktrees.directory` in `~/.config/herdr-app/settings.json`:
   ```sh
   mv ~/.herdr/worktrees ~/.herdr/worktrees.pre-owc-backup
   ln -s "/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees" ~/.herdr/worktrees
   ```
   Update `~/.config/herdr-app/settings.json` to include `"worktrees": { "directory": "/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees" }` (preserving all existing keys).
4. **(Agent)** Verify existing Herdr worktrees resolve cleanly:
   ```sh
   readlink ~/.herdr/worktrees
   git -C ~/.herdr/worktrees/arena-crm/inetha-bb status -sb
   ```
5. **(You)** Reopen **Herdr.app**, verify existing worktree panes/repos open, and test creating + removing a throwaway Herdr worktree to confirm it lands on the OWC SSD.
6. **(Agent, after verification)** Remove `~/.herdr/worktrees.pre-owc-backup`.

**Rollback (if anything fails before step 6):** Quit Herdr, `rm ~/.herdr/worktrees && mv ~/.herdr/worktrees.pre-owc-backup ~/.herdr/worktrees`.

**Phase 2 Exit Criteria:**
- [x] `~/.herdr/worktrees` is a symlink pointing to `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees` (and `~/.config/herdr-app/settings.json` sets `worktrees.directory`).
- [x] Existing Herdr worktrees (`arena-crm/inetha-bb`, `dotfiles/pr-9-subagent-test-state`) resolve cleanly.
- [x] A newly created Herdr worktree is verified on disk under `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees/` (`docs/owc-herdr-smoke` verified on `/dev/disk5s1` and cleanly removed).
- [x] `~/.herdr/worktrees.pre-owc-backup` is removed after verification.

---

## Phase 3 — Cross-Machine Orca Access (`dmitris-macbook-pro` ↔ `yuris-macbook-pro`) (Human GUI + Agent verify)

1. **Keep the server reachable ("at all times"):**
   - **(You)** On `dmitris-macbook-pro`, ensure macOS power settings prevent sleep when plugged in (**System Settings → Battery / Energy → Prevent automatic sleeping on power adapter when the display is off**), and keep Orca Desktop running (or use `orca serve` as a background daemon if you prefer headless operation).
   - Confirm Tailscale stays connected across wake/reboot.
2. **Share `dmitris-macbook-pro` as a Remote Orca Server:**
   - **(You)** On `dmitris-macbook-pro`, open **Orca → Settings → Remote Orca Servers**.
   - Click **Share** next to **Share this computer**.
   - Under **Who will open the link**, choose **Another device**.
   - Under **Address**, select your Tailscale IP (`100.79.210.23`).
   - Click **Create link** and copy the **Access link** (treat it like a password — do not paste it in chat or commit it).
3. **Pair from `yuris-macbook-pro`:**
   - **(You)** On `yuris-macbook-pro`, open **Orca → Settings → Remote Orca Servers → Add server**.
   - Paste the access link, name it `Dmitri Mac (OWC)`, and click **Add server** → **Connect**.
   - *(Optional)* Under **New projects open on**, select `Dmitri Mac (OWC)` if you want new workspaces opened from Yuri's Mac to default to the OWC-backed server.
4. **End-to-end verification:**
   - **(You)** From `yuris-macbook-pro`, open `arena-crm` on `Dmitri Mac (OWC)`, open an existing worktree, and create a test worktree.
   - **(Agent, on `dmitris-macbook-pro`)** Confirm the new test worktree appears under `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces/arena-crm/`.
5. *(Optional bidirectional compute)* Repeat steps 2–3 in reverse if you also want to dispatch extra parallel agents onto `yuris-macbook-pro`'s CPU/RAM from Dmitri's Mac.

**Phase 3 Exit Criteria:**
- [x] `Dmitri Mac (OWC)` shows **Connected** in Orca on `yuris-macbook-pro` (`ci-runner`, `ws://100.79.210.23:6768`; verified via `orca pair devices --environment local` and `orca environment list` on `yuri-herdr`).
- [x] Opening an existing worktree and creating a new worktree from `yuris-macbook-pro` writes to `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces/` on `dmitris-macbook-pro` (remote worktree list and `docs/owc-remote-smoke` create/verify/remove on `/dev/disk5s1` verified via `hc exec --on yuri-herdr`).
- [x] Power/sleep settings on `dmitris-macbook-pro` keep Orca + OWC SSD reachable while plugged in (`AC Power: sleep 0, womp 1, tcpkeepalive 1`).

---

## Phase 4 — Cross-Machine Herdr Access (`yuris-macbook-pro` → `dmitris-macbook-pro`) (Human + Agent)

You already have `yuri-herdr` configured from Dmitri's Mac → Yuri's Mac (`docs/herdr-worker.md`). This phase mirrors that so `yuris-macbook-pro` can also reach Herdr sessions and OWC-backed worktrees on `dmitris-macbook-pro`.

1. **(You)** On `dmitris-macbook-pro`, verify **System Settings → General → Sharing → Remote Login (SSH)** is enabled for your user.
2. **(You)** On `yuris-macbook-pro`, ensure your SSH public key is authorized in `~/.ssh/authorized_keys` on `dmitris-macbook-pro` and add a Tailscale host alias in `~/.ssh/config`:
   ```sshconfig
   Host dmitri-herdr
     HostName 100.79.210.23
     User dmitrijarkov
   ```
3. **(You)** From `yuris-macbook-pro`, test SSH + Herdr connectivity:
   ```sh
   ssh dmitri-herdr 'readlink ~/.herdr/worktrees && hc --version'
   ```
4. **(You)** Add `dmitri-herdr` as a saved remote machine in Herdr on `yuris-macbook-pro` and open a pane inside an OWC-backed worktree.

**Phase 4 Exit Criteria:**
- [x] `ssh dmitri-herdr` succeeds over Tailscale from `yuris-macbook-pro` (`ci-runner` dedicated `~/.ssh/id_ed25519_dmitri_herdr` -> `100.79.210.23`, verified returning `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees` and `hc 0.1.23`).
- [x] Herdr on `yuris-macbook-pro` can attach to `dmitris-macbook-pro` and open/create worktrees on `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees/` (registered in `hc` as `dmitri-herdr` and in `herdr --session arena-worker` as `Dmitri` -> `arena`; remote `owc-yuri-herdr-smoke` create/verify/remove on `/dev/disk5s1` verified).

---

## Phase 5 — Worktree Lifecycle Hygiene & Treehouse Retirement (Agent audit + Human approval)

1. **Configure Orca automatic cleanup (prevents 50+ worktree sprawl):**
   - **(Agent)** Register/verify `orca` CLI on PATH (if needed, via **Settings → General → Orca CLI**) and run:
     ```sh
     /Applications/Orca.app/Contents/Resources/bin/orca workspace cleanup preview
     ```
   - **(You)** Review **Settings → Workspace Cleanup** in Orca and enable rules you are comfortable with (e.g., auto-clean merged/stale worktrees).
2. **Optimize `arena-crm` for Orca worktrees (optional, recommended):**
   - **(Agent)** Draft `orca.yaml` (`worktree.sharedDirectories` + `scripts.setup`) and `.worktreeinclude` (e.g. `.env` files) for `arena-crm` so new worktrees on the OWC SSD spin up fast without duplicating heavy caches.
3. **Retire legacy Treehouse worktrees safely:**
   - **(Agent)** Audit all remaining worktrees under `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Treehouse/` for uncommitted changes or unpushed commits, producing a clean keep-vs-prune table.
   - **(You)** Approve removal of merged/clean Treehouse worktrees (`git worktree remove` / `git worktree prune`), keeping any active ones until merged. Leave `docs/treehouse-owned-installation.md` and recovery archives untouched until you explicitly decide to remove the Nix package.

**Phase 5 Exit Criteria:**
- [x] Orca Workspace Cleanup rules are reviewed and configured (`~/.local/bin/orca` registered on PATH; `orca workspace cleanup preview` verified; user confirmed Workspace Cleanup review).
- [x] Legacy Treehouse worktrees are audited; stale ones are pruned or explicitly marked for retention (9 merged+clean+0-unpushed worktrees pruned cleanly; `firstmate-8bf1b0/6` retained for dependent `busyblue` worktrees, recovery archives and remaining 64 dirty/unpushed/unmerged/fixture checkouts retained).

---

## Phase 6 — Dotfiles Documentation (Agent)

Follow the concise, operational style of [docs/container-runtime-storage.md](../container-runtime-storage.md) and [docs/herdr-worker.md](../herdr-worker.md):

1. **(Agent)** Create `docs/worktree-external-storage.md` in `dotfiles` documenting:
   - The OWC Envoy Ultra directory layout (`Orca/workspaces`, `Herdr/worktrees`, legacy `Treehouse/`) and symlink contract (`~/orca/workspaces`, `~/.herdr/worktrees`).
   - Drive-safety rules: quit Orca & Herdr before ejecting the OWC SSD; verify mount before launching after an unexpected disconnect; APFS cross-volume symlink behavior when primary repos live on internal SSD.
   - Cross-machine topology: `dmitris-macbook-pro` (`100.79.210.23`) as the OWC-backed Orca Remote Server + Herdr host, `yuris-macbook-pro` (`100.94.101.34`) as Orca client + `dmitri-herdr` SSH client (plus existing `yuri-herdr` worker relationship).
   - Verification commands (`readlink`, `git worktree list`, `orca workspace cleanup preview`, `tailscale status`).
2. **(Agent)** Add a brief cross-reference from `README.md` (or `docs/herdr-worker.md`) pointing to `docs/worktree-external-storage.md`.

**Phase 6 Exit Criteria:**
- [x] `docs/worktree-external-storage.md` exists in `dotfiles` and accurately reflects the verified on-disk paths and Tailscale topology.
- [x] Cross-reference is added and no secrets, pairing URLs, or credentials are committed.

---

## Final Migration Completion Criteria

The migration is **complete** when all of the following are true:

- [x] **Orca on OWC SSD:** `~/orca/workspaces` → `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Orca/workspaces`; existing and newly created Orca worktrees reside on the OWC SSD.
- [x] **Herdr on OWC SSD:** `~/.herdr/worktrees` → `/Volumes/OWC Envoy Ultra/20_PROJECTS/Development/Herdr/worktrees`; existing and newly created Herdr worktrees reside on the OWC SSD.
- [x] **Cross-machine Orca:** `yuris-macbook-pro` connects to `dmitris-macbook-pro` via Remote Orca Server over Tailscale and can open/create/review OWC-backed worktrees seamlessly.
- [x] **Cross-machine Herdr:** `yuris-macbook-pro` connects to `dmitris-macbook-pro` via `dmitri-herdr` over Tailscale and can open/create OWC-backed worktrees seamlessly.
- [x] **Always-available host:** `dmitris-macbook-pro` power/Tailscale settings keep the server reachable whenever plugged in.
- [x] **Documented in dotfiles:** `docs/worktree-external-storage.md` is written, verified against live state, and contains zero secrets.
