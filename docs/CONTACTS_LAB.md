<!-- docs/CONTACTS_LAB.md -->

# Offline Contacts laboratory

Scope is limited to disposable guest imports and exports of fictional data for
[#85](https://github.com/scarver2/abbu/issues/85) and
[Showcase #152](https://github.com/scarver2/activeadmin-react-showcase/issues/152).
Archive restore replaces the current contact collection. Never run this on a
personal machine or a user account containing contacts. Never open a host
address book, connect a service, or attach an existing library.

## Reproduce the baseline

1. Create a fresh Apple Silicon macOS VM from Apple's
   `UniversalMac_15.6.1_24G90_Restore.ipsw` with Parallels Desktop 27.1.0
   (58756). Disable all integrations, enable isolation and **remove** the
   network adapter with the VM shut down. A disconnected adapter still left
   a route in setup here. Cold boot after removal.
2. Run `bin/lab-check /absolute/path/to/disposable.macvm` on the host
   before boot and again before testing. Requires xmllint and this Parallels
   config layout. Missing or ambiguous flags fail closed. Inspect devices
   separately for external disks and shared folders.
3. Use a new local test account, no migration, Apple Account, sync, guest tools
   or Internet Accounts. Check the guest's Accounts settings and volumes.
   Require no IPv4 or IPv6 state in `scutil --nwi` and no route from
   `route -n get default`. Stop if any check changes.
4. Record `sw_vers`, Contacts About version and bundle build, locale and
   settings. This run used macOS 15.6.1 (24G90), Contacts 14.0 (2695.500.71),
   US English, Pacific time, default settings and File → Export → Contacts
   Archive with no option changes. The guest showed only Macintosh HD and
   the Tools installer. No tools were installed.
5. Preserve a powered-off factory copy. In this guest Contacts created a
   local My Card for the fictional account. Delete only that guest-created
   card in Contacts, confirm **No Cards**, shut down fully and clone the
   whole VM bundle on APFS with `cp -cR` to a fresh private checkpoint.
6. Restore by cloning the cold checkpoint to a new path, moving the stopped
   working bundle aside and placing the clone at its original path. Never boot
   two copies together. Repeat preflight. The smoke test saved first name
   Reset and last name Canary, exported twice, then restored the empty copy.
   After login Contacts showed **No Cards** again.

## Transfer and teardown

Use the powered-off guest's Data volume only. Verify the backing disk and
partition mapping on each attach. Copy synthetic inputs to /Users/Shared in a
working clone. Extract only named exports from guest Documents or Shared on a read-only
mount. Unmount and detach before boot. Keep originals private and use fresh
disposable analysis copies, including SQLite sidecars. Never commit a raw
archive, VM, log, account identifier or machine-specific path.

After testing, shut down and detach all guest disks. Retain only necessary
private evidence for review. When review ends, remove this lab VM from
Parallels, discard its working copies, checkpoints, credentials and private
staging, and verify unrelated VMs and the installer remain untouched.

See the [writer decision](WRITER_DECISION.md) for the remaining gates.

—
Stan Carver II
Made in Texas 🤠
https://stancarver.com
