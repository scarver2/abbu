<!-- docs/CONTACTS_IMPORTS.md -->

# Apple archive import experiments

[Issue #87](https://github.com/scarver2/abbu/issues/87) remains under review.
Scope is the [local 24G90 guest and minimal case](CONTACTS_EVIDENCE.md).
No private schema was synthesized. Never try a replacement import on a
personal account.

## Procedure

Start each trial from an independent clone of the empty offline guest with
test inputs staged in guest Shared. Confirm No Cards. In Contacts choose
File → Import, select the trial package, confirm Replace All, inspect the UI,
then export a new archive. Shut down and compare disposable copies with
`Abbu.open(path, strict: true).contacts`. Preserve the original exports.
Each trial used a fresh .abbu directory containing only the files indicated.

| Input | Guest UI | Re-export readback | Result |
| --- | --- | --- | --- |
| Original AddressBook-v22.abcddb and its matching -wal | Reset Canary | Reset Canary | Name preserved |
| Single AddressBook-v22.abcddb after SQLite checkpoint on a disposable analysis copy | Reset Canary | Reset Canary | Name preserved |
| Original AddressBook-v22.abcddb alone before checkpoint | No Cards | Previous synthetic setup card | Wrong state |

The second input arose when the previous eager reader opened a writable
working copy and SQLite applied its WAL on close. Its database SHA-256 was
`711bfa5497600e9e6297d4e4b83903a4638b39b4310466d1ab8b6587da84056d`.
The stale input omitted a 939392-byte WAL. Both positive re-exports retained
the given and family names and had empty email, phone, note, membership and
date fields. All three re-exports matched the original primary schema hash.
Their [inventory digests](CONTACTS_EVIDENCE.md), in trial order, were

1. `9e7c1f0c4447298f4579831324aa6035098f244b72ea3ef579062b99d9a2ac06`
2. `9d6b92b7b7d099f07d12a05244d308c2fb9610f74d46084a6fe36730357484d1`
3. `0d7f6d7e0f7427bbcb7cfa22029025efecc83caefe80c6a1237557169949e9ce`

## Decision for review

One self-contained Apple database sufficed for this name-only case without
the assistant database, Metadata subtree or original shared memory file.
The log is essential when it holds committed changes. A replacement dialog
or an apparently empty UI does not establish correct restoration.

The minimum internal schema, generation of Core Data metadata and identifiers,
photo variants, source boundaries, calendar variants and preservation of
provenance remain unverified. All other builds and synced stores are outside
this matrix. The observations cannot certify a generated archive. Keep
[#88](https://github.com/scarver2/abbu/issues/88) gated on independent review
and further schema evidence, then require the generated rich round trip in
[#89](https://github.com/scarver2/abbu/issues/89) before any downstream pin.
See the [writer decision](WRITER_DECISION.md).

—
Stan Carver II
Made in Texas 🤠
https://stancarver.com
