<!-- docs/CONTACTS_EVIDENCE.md -->

# Local Apple archive observations

Only macOS 15.6.1 (24G90), Contacts 14.0 (2695.500.71), local On My Mac,
US English and Pacific time. Follow the [lab procedure](CONTACTS_LAB.md).
These are private Apple exports, summarized for [#86](https://github.com/scarver2/abbu/issues/86).
The raw database can contain deleted rows and local identifiers even when the UI
shows no contacts. Keep it outside version control.

## Repeatable inputs

Export twice without editing each case. Start from the cold empty checkpoint
before changing cases. Use File → Export → Contacts Archive with defaults.

- Empty has no cards. Minimal has only Reset Canary, entered as given and
  family names in the guest UI.
- Run `mise exec -- ruby script/lab_seed.rb > tmp/seed.vcf` from the checkout
  after creating tmp. Transfer only the vCard to the offline guest, import
  both cards, select both and choose File → New List From Selection. Keep
  the default name `untitled list`. The seed SHA-256 here was
  `1e72b6e4764826a464ce4e2d52f1b94fee50f92d014bdad571702b6175489a97`.
- Zoë Test has zoe@example.invalid (Home), lab@example.invalid (Atelier),
  +12025550123 (Mobile), +12025550124 (Work), note “雪 and café”, birthday
  2000-02-29, Launch 2020-03-04 and a blue PNG. Lee Example has no photo
  or additional fields. Both belong to the list.

## Inventory and comparison

Each bundle contained AddressBook-v22.abcddb and ABAssistantChangelog.aclcddb,
each with -shm and -wal, plus Metadata/.info and an ABInfo file. Minimal added
one ABPerson, rich added two ABPerson and one ABGroup. No Sources subtree.
Each pair matched byte-for-byte by the inventory digest below. Fresh stores
may allocate different identifiers. This is a run record, not a portable hash.

| Case | Files | SHA-256 of sorted inventory including hidden files |
| --- | ---: | --- |
| Empty ×2 | 8 | `1e0eea8524a97cd96edaba7d15498843015a932f249f371ad84fc75a2e29c23d` |
| Minimal ×2 | 9 | `bc35e3d69cbc95569b35cc53b79712a195f14247c2d7fd8e38029ffe299754c6` |
| Rich ×2 | 11 | `72b4d5436e7d298213f3f8978d226fdb2bd31dde9a3b36dd1f4b8792f1b20450` |

Hash each regular file before opening SQLite. Sort by relative path and
concatenate path, NUL, lowercase hex SHA-256 and LF for each file. Hash the
result. All primary schema hashes were
`626ca433fc4b2bb860454b3ae0e10e24b10066574edf3c5d4832515dc7769ed2`
using non-null sqlite_master.sql ordered by type and name, joined with LF.

On disposable copies, the original strict reader rejected both populated cases
because ZABCDDATECOMPONENTS lacked ZOWNER and ZLABEL. This exact table was
empty in all six. The revised reader allows that empty shape alongside
ZABCDCONTACTDATE and retains diagnostics for populated unknown components.
Strict reads yielded 0, 1 and 2 contacts. The names, phones, emails, note,
dates and memberships matched. Home, Mobile and Work carried Apple's
`_$!<…>!$_` wrapper. Atelier and Launch remained literal. Entity 22 contacts
linked to entity 19 group via two Z_22PARENTGROUPS rows in this local database.

**Photo gap.** Zoë's ZTHUMBNAILIMAGEDATA held 0x01 and the exact 177-byte PNG
(SHA-256 `f9524cd2e0898e85de0957cbcfba1032e1bca5ac495df661b68193ac1ca87f04`).
ZIMAGEDATA was null and neither card had a resolved image path. This observation
does not justify treating every thumbnail as an original or stripping a byte
from other samples. Strict parsing alone cannot certify preservation.

The synthetic `:v22_thumbnail` case in `spec/support/schema_layout_fixtures.rb`
shares the seed generator’s blue square. Its strict read regression covers
both the prefixed blob and the unpictured contact, including the current
absence of a resolved path. No Apple database or exported photo is required.

See the [import experiments](CONTACTS_IMPORTS.md).

—
Stan Carver II
Made in Texas 🤠
https://stancarver.com
