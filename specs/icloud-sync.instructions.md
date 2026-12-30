---
description: "Use when implementing or changing iCloud synchronization, iCloud Documents storage, conflict resolution, cloud availability, or cloud data management."
---

# iCloud Documents Synchronization Contract

## Scope

OpenClient synchronizes conversations, their text drafts, attachments and folder organization, the user profile, memory items, custom prompt templates, and
their deletion metadata through the private iCloud Documents container. The contract is file based through `Codable` and
`FileManager`; SwiftData, CloudKit records, third-party databases, and server-side synchronization are outside its scope.

## Data-Safety Guarantees

- Existing local and cloud JSON files are user data and remain readable across compatible upgrades.
- Empty or missing data, unavailable containers, pending downloads, decode failures, and unsupported schemas never imply
  deletion.
- Writes and deletes begin only after all reconciliation inputs and deletion metadata that can affect the decision are
  current and validated.
- Reconciliation is deterministic and idempotent. At most one operation mutates local or cloud state at a time; triggers
  received during a run are coalesced into at most one follow-up run.
- Permanent deletion requires explicit user intent or durable deletion metadata created by that intent.
- A category failure is retained as a partial result and never converted into global success. Most category operations use
  asynchronous file coordination; conversation preflight also retains synchronous snapshot boundaries. Do not introduce
  additional main-actor file work unless the task explicitly changes those boundaries.

## Version 1 Container And Layout

Both app targets use the private ubiquity container `iCloud.com.artcc.openclient-llm` with the `CloudDocuments` service.
Neither the developer nor the configured LiteLLM server can access it.

```text
Documents/
  Conversations/<conversation UUID>.json
  ConversationDrafts/<conversation UUID>.json
  Attachments/<conversation UUID>/<attachment file>
  ConversationTombstones/<conversation UUID>.json
  ConversationTombstones.json
  ConversationDeleteAll.json
  ConversationFolders/<folder UUID>.json
  ConversationFolderMemberships/<conversation UUID>.json
  ConversationFolderTombstones/<folder UUID>.json
  UserProfile.json
  UserProfileDeletion.json
  PromptTemplates/<template UUID>.json
  PromptTemplateTombstones/<template UUID>.json
  Memory.json
  MemoryTombstones.json
  CloudPurgeMarker.json
  CloudPurgeJournal.json
  SyncManifest.json
```

`ConversationTombstones.json` is the legacy aggregate tombstone file and is merged with per-record tombstones.
`ConversationDeleteAll.json` remains compatible conversation-wide deletion metadata. New user records are never stored in
metadata files. `CloudPurgeMarker.json` is the shared global deletion barrier, and `CloudPurgeJournal.json` records
per-category purge progress; neither is a user record.

## Schema And Serialization

Version 1 is the current schema. A missing `SyncManifest.json` is valid legacy Version 1 and never means that the container
is empty or unsupported. When present, the additive manifest is:

```json
{
  "format": "com.artcc.openclient-llm.icloud-sync",
  "schemaVersion": 1,
  "minimumReaderVersion": 1
}
```

Version 1 payload files use the compatible `Codable` models and defaults implemented for conversations, memory, prompt
templates, user profiles, tombstones, and purge metadata. Adding a required field that existing Version 1 readers cannot
decode is an incompatible schema change.

- `format` matches exactly. Versions are positive, `minimumReaderVersion <= schemaVersion`, and mutation is allowed only
  when `minimumReaderVersion` is supported. Unknown fields are ignored.
- A malformed manifest, unknown format, invalid version range, or unsupported minimum reader version makes cloud storage
  read-only for that run: no write, migration, or deletion is allowed.
- An incompatible layout requires a new schema version and explicit tested migration. Migration writes, reads back, and
  validates the new representation before recording completion; replaced or removed files are first preserved in local
  recovery storage, and old cleanup waits for verified synchronization.
- Synchronized JSON uses sorted, pretty-printed keys and ISO 8601 dates. Category data written through `SyncJSONCoding`
  uses the canonical UTC representation with microsecond precision; auxiliary metadata written through the generic cloud
  writer uses `JSONEncoder`'s ISO 8601 strategy. Writes are atomic, coordinated where required, and byte-checked after
  writing. Category flows perform any additional decode verification required by that format.

## Runtime Contract

Persisted `isCloudSyncEnabled` records user intent only. Availability and `CloudSyncStatus` are ephemeral:

| `CloudSyncStatus` | Meaning |
|---|---|
| `disabled` | User intent is off; no synchronization work is active. |
| `checkingAvailability` | Account, container, schema, and initial metadata are being resolved. |
| `idle(lastSuccessfulSyncAt:)` | Intent is enabled and no reconciliation is active; startup may publish it before the current availability preflight completes. |
| `synchronizing` | Serialized reconciliation is running. |
| `waitingForDownloads` | Required ubiquitous items are not current; no writes are allowed. |
| `synchronized(lastSuccessfulSyncAt:)` | Every data category succeeded in the same run. |
| `unavailable` | The account or container is unavailable; user intent may remain enabled. |
| `failed` | A non-pending failure affects the recorded categories. |
| `incomplete` | Categories have mixed pending, unavailable, or failed outcomes; unaffected work is not reported as global success. |

The last successful date and an initial `idle` state are local diagnostic state, not proof of present availability.
Disabling sync cancels pending work and observation without deleting data. Enabling performs availability, schema, and
metadata preflight before any user-data write.

## Reconciliation

Each category follows the same safety sequence: resolve the container and schema; gather metadata and request placeholder
downloads; stop without writes if required input is pending; decode local, cloud, and deletion inputs independently; merge
deterministically; persist and verify local then cloud output; and apply deletion only after its metadata is durable.

- Local-only records upload and cloud-only records download unless rejected by durable deletion metadata. An empty side
  contributes no records and never removes records from the other side.
- Conversations are keyed by `Conversation.id`; the newest valid `updatedAt` wins. A tombstone rejects versions not newer
  than its deletion date. Attachments are children of conversations; referenced files are materialized, and unreferenced
  cloud folders are removed only after verified parent reconciliation.
  Local edits can retain an already stored reference whose bytes are missing, so the file can be recovered later.
  Require bytes for new references and for cloud reconciliation.
- Composer drafts belong to existing conversations and reconcile by conversation UUID and their own `updatedAt`.
  An explicitly cleared draft retains an empty text revision so an older offline copy cannot reappear. Editing a draft
  does not change the conversation timestamp, history, or attachments. Drafts follow conversation deletion and purge;
  missing draft files in older containers are valid.
- Folder organization is additive within the conversations category. Each folder has `id`, `name`, and `updatedAt`;
  each membership has `conversationId`, an optional `folderId`, and an independent `updatedAt`. Moving a chat or renaming
  a folder does not change the chat payload, timestamp, or attachments. An explicit move to the root persists a nil
  destination, so older assignments cannot reappear. Missing directories are valid legacy input.
- Folder names and memberships reconcile by UUID, newest revision first; different values at the same revision use
  canonical JSON byte order and preserve the loser locally. Folder deletion permanently retires that UUID via a durable
  tombstone (`id`, `deletedAt`); references to unavailable folders display as unfiled and never recreate folders.
  A deleted conversation's membership is removed; a recreated conversation cannot inherit a pre-deletion assignment.
- The folder files participate in the same snapshot, download preflight, coordinated compare-and-apply, metadata
  observation, and purge category as conversations. The conversation delete-all and global purge barriers also reject
  stale folder payloads and memberships; per-folder deletion tombstones remain durable across purge. Local reset removes
  folder state and recovery copies without publishing a cloud tombstone.
  The local organization file is verified inside the conversation transaction for imports and first-save placement.
  Initial placement is provisional locally until reconciliation confirms the chat is new to iCloud. A cloud-existing
  chat keeps its placement (including unfiled) over a stale first-save retry; an explicit subsequent move is a normal
  membership edit. The provisional marker is neither synchronized nor exported.
- Memory is merged by `MemoryItem.id`, and custom templates by `PromptTemplate.id`, using their modification values and
  durable per-item deletion metadata. Built-in templates are not cloud user data.
- Keep the template draft and its ID on a failed save. If only upload or verification fails, display the saved
  local revision and identify the synchronization failure. Reuse the ID when retrying.
- Keep an unsaved memory draft and its ID on local failure. Assign creation time at save. For editor updates, check
  the original item inside the serialized mutation. Retry only synchronization if the local mutation already succeeded.
- The profile is a singleton resolved by modification metadata and `UserProfileDeletion.json`. Unsafe automatic choices
  remain conflicts.
- Equal modification values with different content are deterministic conflicts; the losing valid representation is
  preserved in local recovery storage before replacement.

## Tombstones And Purge

- Individual deletion stores durable metadata before removing payloads. Tombstones merge by newest deletion date and are
  retained so offline devices cannot resurrect stale records.
- Delete-all stores `CloudPurgeMarker.json` before deleting any category and journals per-category completion for safe,
  resumable cleanup. The marker rejects records whose modification value is not newer than `deletedAt`; later records can
  synchronize normally.
- Deletion is idempotent. An absent payload is success only when the required deletion metadata exists. Metadata is not an
  independently deletable user record.
- Partial purge failures preserve the marker and unfinished categories for retry; they never report complete deletion.
  Refresh the inventory after partial success. If journal creation failed after writing the marker, reuse that marker
  on retry. Another device completing a category does not satisfy this device's pending local cleanup.
- Queue Spotlight removal for the conversation IDs deleted at local commit, even if recovery cleanup later fails.
  Reset clears the conversation index domain.

## Availability, Recovery, And Privacy

- The Settings window changing sync intent coordinates the runtime transition once, including any explicit account
  approval. Other windows update their controls and invalidate pending work. Reset also stops the coordinator.
- Disabling sync invalidates pending history retries and their results, even if sync is immediately re-enabled.
- Availability requires a current ubiquity identity and resolvable container URL. Identity changes and app activation
  invalidate the snapshot and require a new preflight.
- Metadata observation exists only while intent is enabled and the container is available. It establishes an initial
  baseline; events are debounced and coalesced, and idempotent comparison prevents write feedback loops.
- Errors distinguish unavailable account/container, pending downloads, unsupported schema, invalid data, coordinated file
  access failure, insufficient storage, and partial category failure. Later metadata, lifecycle, or user triggers can start
  another reconciliation; disabling sync cancels pending work.
- A valid losing or replaced representation is preserved in local recovery storage. Corrupt recognized JSON is preserved
  and reported; unrelated or unrecognized files may be ignored. Recovery never uploads unvalidated data.
- Logs never contain raw paths, profile or memory content, conversation content, or attachment content.

## Certification

Changes to synchronization behavior require:

- Unit coverage against an injectable temporary cloud root.
- Deterministic two-device coverage with separate local roots and one shared cloud root.
- Cases for local-only, cloud-only, equal, divergent, pending, unavailable, corrupt, deleted, partial, and repeated inputs.
- iOS verification and a macOS build for shared synchronization changes; add platform-specific tests when a suitable test
  target exists.
- Manual two-installation validation with a test iCloud account when changing placeholder, metadata-query, identity, or
  other behavior that the local harness cannot reproduce faithfully.
