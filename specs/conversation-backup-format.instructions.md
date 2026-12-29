---
description: "Use when exporting, importing, restoring, validating, or versioning OpenClient conversation backups."
applyTo: "openclient-llm/Shared/Features/Chat/**/*.swift"
---

# Conversation Backup Format Specification

## Scope

This specification defines the interoperable OpenClient JSON backup contract and, separately, the behavior of the current
importer. A single-conversation export contains one entry in `conversations`; a complete backup uses the same format and
contains every conversation and folder available at export time. Conversations and folder placement for a full backup
are read together in one local storage snapshot.
Discard prepared single-chat share data when changing conversations or saving a new revision. History shares JSON
for the selected revision only. A matching title must never cause a different conversation to be shared.

## Interoperable Version 1 Contract

```json
{
  "format": "com.artcc.openclient-llm.conversations",
  "version": 1,
  "exportedAt": "2026-07-13T08:00:00Z",
  "conversations": [
    {
      "conversation": { "...": "Persisted Conversation fields" },
      "attachments": [
        {
          "messageId": "UUID",
          "attachmentId": "UUID",
          "data": "base64"
        }
      ]
    }
  ],
  "folders": [
    { "id": "Folder UUID", "name": "Projects", "updatedAt": "2026-07-13T08:00:00Z" }
  ],
  "memberships": [
    { "conversationId": "Conversation UUID", "folderId": "Folder UUID", "updatedAt": "2026-07-13T08:00:00Z" }
  ]
}
```

| Field | Type | Required | Contract |
|---|---|---|---|
| `format` | String | Yes | Exactly `com.artcc.openclient-llm.conversations`. |
| `version` | Integer | Yes | Exactly `1`. |
| `exportedAt` | ISO 8601 date | Yes | Document creation time. |
| `conversations` | Array | Yes | Zero or more exported conversations. |
| `conversation` | Object | Yes | A persisted `Conversation` encoded by the Version 1 model contract. |
| `attachments` | Array | Yes | Portable binary payloads referenced by `conversation`. |
| `attachments[].messageId` | UUID | Yes | Message containing the attachment metadata. |
| `attachments[].attachmentId` | UUID | Yes | Attachment identifier on that message. |
| `attachments[].data` | Base64 string | Yes | Binary attachment content. |
| `folders` | Array | No | Live folders, including empty ones; each has `id` (UUID), `name` (string), and `updatedAt` (ISO 8601 date). |
| `memberships` | Array | No | Placement records with `conversationId` (UUID), optional `folderId` (UUID), and `updatedAt` (ISO 8601 date). |

Version 1 rules:

- Dates are ISO 8601. Required fields must decode; unknown JSON keys are ignored.
- `folders` and `memberships` are independent, additive Version 1 fields. Missing arrays mean no records. Older
  Version 1 readers restore conversations and ignore both fields. Single-conversation exports always omit both;
  complete backups omit empty arrays and can contain only empty folders, or no conversations or folders at all.
- Folder IDs must be unique. Names must be non-empty after trimming whitespace and newlines. Names need not be unique.
  Each membership references a conversation in the document, at most once; a non-null `folderId` references a folder
  in the same document. A missing/null `folderId` or absent membership means unfiled. Complete exports exclude
  memberships for unavailable conversations and represent assignments to a deleted folder as unfiled. Deletion markers
  and internal synchronization records are never exported.
- A conversation requires `id`, `title`, `modelId`, `messages`, `createdAt`, and `updatedAt`. Each message requires `id`,
  `role`, `content`, and `timestamp`. Attachment metadata requires `id`, `type`, and `fileName`. Their decoders supply the
  compatible defaults for fields added during Version 1.
- In storage only, an on-device `modelId` appends `#` and the conversation's uppercase UUID to the namespaced
  catalog ID. This survives older clients re-encoding the conversation. Other IDs are literal server IDs, including
  leading tildes. If a server uses the same reserved namespace and exact conversation suffix, retain the catalog's
  extra leading `~` in storage. Decode before remapping conversation UUIDs and re-encode with the new UUID.
- Conversation and message UUIDs are unique across the document. Each payload references attachment metadata on its
  declared message, and a message cannot contain duplicate payload entries for the same attachment UUID.
- Attachment bytes live in `attachments`; metadata `fileRelativePath` is retained only for Codable compatibility and is
  never a portable restore location. An unreadable local file may be omitted without preventing conversation export.
- Optional fields remain optional for older Version 1 documents. This includes model parameters, pin state, tags,
  `tagColors`, branch references, compacted-context metadata, `imageGenerationAttempted`, and `imageOperationAttempted`;
  their model decoders define
  defaults. Tags without a color use orange.
- `contextWindowTokens`, when present, is greater than zero. A context summary and its inclusive cursor are an indivisible
  pair: the summary is non-empty and the cursor identifies a message in the same conversation. If another message follows
  that cursor, it is a user message.
- Tag names remain strings in `tags`; optional `tagColors` maps those names to stable semantic color identifiers.
- Preserve the optional message `generatedOnDevice` Boolean across import and branching. A true value prevents
  automatic remote Markdown image loads even after a model switch. Its absence preserves legacy rendering.
- The optional `imageOperationAttempted` string records `generation`, `editing`, or `unknown`. Missing values remain nil;
  unrecognized future strings decode as `unknown` without losing the reservation. Import and branching preserve this local
  metadata, which is not model-facing content. A legacy Boolean reservation without identifiable operation remains consumed.
- The optional message `responseInterruption` string records `backgroundTaskEnded` or `unknown`. Missing values remain nil;
  future string values decode as `unknown` without invalidating the conversation. It is presentation metadata for a visible
  assistant response, not model-facing content or evidence of a currently running task. Import and branching preserve it,
  including on an empty assistant placeholder; neither operation starts or retries a request.

## Current Importer Behavior

- The importer decodes the complete document with ISO 8601 dates, then validates `format`, `version`, identifiers,
  attachment references, and context metadata before persisting anything. Malformed UUIDs, dates, or required fields
  invalidate the document; unsupported format or version is rejected explicitly after decoding.
- Imported conversations, messages, and attachments receive new UUIDs. Existing conversations are never overwritten.
  Parent-conversation and branched-message references are remapped independently when their UUID exists in the imported
  document; references without a mapped UUID are removed. Summary cursors use the message UUID map.
- Imported folders also receive fresh UUIDs, including empty folders. Memberships are rewritten with the imported
  conversation and folder IDs. Restored names are trimmed. New conversations, folders and placement records use the
  import time for their revision. At commit, revisions that would not survive the effective synchronized purge/delete-all
  or local-reset barrier are advanced to the next durable revision; already-newer stored revisions and chat creation
  dates are preserved. This also applies to backups containing only folders.
  Existing same-named folders are not reused. Invalid organization rejects the whole document
  before persistence. The import result includes the count of restored folders, even when the conversation count is zero.
- Attachment payloads are decoded and written to new local paths; exported paths are ignored. Missing or invalid base64
  for declared attachment metadata skips that attachment and increments `skippedAttachmentCount`; a missing required
  `data` field or an invalid payload reference invalidates the document.
- Repeated attachment UUIDs with identical bytes within one conversation share a new UUID. Conflicting bytes receive
  separate UUIDs per message and ambiguous textual or tool references remain unchanged. UUID scope is per conversation.
- References to successfully restored images are remapped in context summaries, assistant content, and the recognized
  `analyze_images`, `list_image_attachments`, and `edit_image.attachment_id` tool fields. The edit prompt is not rewritten.
  Matching is case-insensitive and limited to complete canonical
  UUID tokens; identifiers, filenames, paths, PDFs, missing payloads, user/system content, prompts, reasoning, and unrelated
  metadata are not rewritten.
- Recognized JSON tool envelopes are remapped without normalizing unrelated content. Malformed, deeply nested, or unknown
  JSON and wrappers remain unchanged rather than invalidating an otherwise valid backup. Tool identity comes from
  `toolName` or an unambiguous assistant call with the same `toolCallId`.
- Import never executes tool calls. Tool transcripts and both image reservation fields are restored as historical
  data only.
- Local persistence is atomic for conversations, attachment bytes, folders, and memberships in one batch: a local write
  or verification failure restores the prior local state for all four. When cloud sync is enabled, synchronization occurs
  before and after the local commit. Local-only imports respect the reset fence. Check for cancellation before
  committing. After commit, present the restored counts with any synchronization or history refresh warning.
  Do not retry or roll back the local batch.

## Privacy And Limits

Backups contain full conversation content, tool transcripts, raw attachment bytes and, for a complete backup, folder
names and organization. Store and share them only through
trusted encrypted locations. Version 1 defines no artificial file-size or conversation-count limit; device storage and
memory are the practical limits.

## Versioning

Any incompatible schema change requires a new integer `version`. Importers must reject unknown versions rather than infer
a schema. Compatibility or migration for another version must be explicit and covered by tests.
