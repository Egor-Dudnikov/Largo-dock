# Largo — MinIO object lifecycle (MVP)

## 1. Назначение и источник истины

MinIO stores binary objects only. PostgreSQL remains the source of truth for ownership, object references, Job state and artifact metadata. A MinIO object must never be treated as user-owned merely because its key is known by a client.

MVP uses private, environment-specific buckets:
- `largo-{env}-audio` — original MP3/WAV uploads.
- `largo-{env}-artifacts` — generated stems, exports and other Job artifacts.
- `largo-{env}-avatars` — profile avatars.

The bucket names are deployment configuration, not hard-coded application constants. Public bucket access is disabled. Object keys are opaque server-generated UUID-based keys; they must not contain email addresses, display names or other PII. The database stores the complete bucket/key reference (bucket may be derived from object class in MVP).

## 2. Retention rules

| Object | Retention | Deletion trigger |
|---|---|---|
| Original uploaded audio | No age-based expiry while any Job references it | Explicit deletion of the last referencing Job, or account deletion |
| Generated stems and other Job artifacts | No age-based expiry while their Job exists | Job deletion or account deletion |
| Avatar | Until replaced, removed or account deleted | Avatar replacement/removal or account deletion |
| Incomplete multipart uploads | Abort after 1 day | MinIO lifecycle rule |
| Temporary objects under reserved `tmp/` prefix | Expire after 1 day; only truly disposable intermediates may use this prefix | MinIO lifecycle rule |
| Unreferenced orphan objects | Delete after at least 24 hours without a DB reference | Reconciliation worker after grace period |

Completed and failed Jobs retain their source audio and artifacts. A failed Job may be retried, and the retry Job can reuse the same `audio_object_key`; therefore age-based expiry of source audio or Job artifacts is not enabled in MVP.

Deleting a Folder removes only `folder_tabs` relations. Deleting a Tab removes the Tab and its folder relations, but does not implicitly delete its parent Job, source audio or Job artifacts. Deleting a Job removes its Tab and artifact metadata through FK cascades; object cleanup is a separate workflow. The original audio is deleted only when no remaining Job references its key.

## 3. Key and object rules

- Go generates unpredictable object keys; clients never choose arbitrary bucket names or object keys.
- Object keys are immutable after successful upload. Replacing an object means writing a new UUID key and updating the database reference.
- Do not overwrite an existing final object key. UUID collisions are treated as errors.
- Object versioning is disabled for MVP; immutable keys avoid hidden old versions and make deletion deterministic. If versioning is enabled later, deletion workflows must remove every version and delete marker.
- Upload validation checks actual file signature, allowed format, size and duration. For generated artifacts, Go verifies the reported object with MinIO HEAD metadata (key, content type and size) before persisting `job_artifacts`.
- MinIO ETag is not assumed to be an MD5 checksum, especially for multipart uploads. If integrity checks are required, use an explicit SHA-256 checksum.
- Incomplete multipart uploads are aborted after 1 day. Permanent object prefixes must not have expiration lifecycle rules.

## 4. Access and security

- Buckets are private; anonymous/public read and write are disabled.
- Browser access is only through short-lived presigned GET URLs issued by Go after ownership checks. Default URL lifetime: 5 minutes. URLs are not stored in PostgreSQL, logs or events.
- Go uses a service identity with only the required bucket operations. Python can read source audio and write generated artifacts, but cannot access avatar objects or delete arbitrary user data.
- MinIO traffic uses TLS; storage volumes/backups use encryption at rest supplied by the deployment platform.
- Object keys and presigned URLs are treated as sensitive operational data and must not be written to application logs.
- Go validates that event-provided artifact keys belong to the expected Job namespace and rejects arbitrary bucket/key references.

## 5. Upload and artifact publication

### Original upload
1. Go authenticates the user, validates the upload and generates a new immutable object key.
2. Go streams the file to the private audio bucket.
3. After successful upload, Go creates the Job and Outbox event in one PostgreSQL transaction, recording the object key.
4. If the DB transaction fails, Go attempts immediate object deletion. A failed cleanup is left for the orphan reconciler.
5. The Job must not be published to RabbitMQ until the transaction commits.

### Python output
1. Python writes each output to a new immutable key in the artifacts bucket.
2. Python publishes the completed event with artifact metadata; it does not write PostgreSQL.
3. Go validates the event, verifies the objects with MinIO HEAD, and inserts Job/artifact/Tab state in the Inbox transaction.
4. If the event is duplicated, Inbox idempotency prevents duplicate metadata. Object keys are stable across retries of the same event.
5. If an object was uploaded but its event never becomes committed, the orphan reconciler removes it after the 24-hour grace period.

## 6. Job deletion and avatar replacement

Job deletion is coordinated by Go:
1. In a transaction, collect the Job's artifact keys and source audio key; create a durable cleanup Outbox event containing the immutable keys; then delete the Job and its dependent PostgreSQL rows.
2. Cleanup worker deletes the Job's artifact objects idempotently.
3. Before deleting the source audio object, query whether any remaining Job references the same `audio_object_key`. Delete it only when the reference count is zero.
4. A missing object is treated as already deleted. Temporary MinIO/network failures are retried with exponential backoff; the cleanup event remains pending until success.

The cleanup payload must contain keys, not just Job IDs, because the relational rows may already have been deleted. Cleanup consumers must be idempotent and safe under at-least-once delivery.

Avatar replacement follows the same pattern: upload a new object first, atomically update `profiles.avatar_object_key` and enqueue deletion of the previous key, then delete the old object asynchronously. Avatar removal sets the DB key to NULL and enqueues the old key for cleanup.

## 7. Account deletion and restore safety

Account deletion is a hard-delete workflow:
1. Mark the account `deletion_pending`; reject new uploads, Job creation, profile changes and other writes; revoke active refresh sessions.
2. Snapshot and deduplicate all object keys referenced by the user's Jobs (`jobs.audio_object_key`), Job artifacts (`job_artifacts.object_key`) and profile (`profiles.avatar_object_key`).
3. Persist a deletion tombstone and the complete key list in the independent deletion ledger **before** deleting any object. The ledger must not live only in the PostgreSQL database being deleted/backed up.
4. Delete all objects idempotently. Keep the ledger record and user row while any deletion is pending or has failed.
5. After all object deletions succeed, delete Outbox/Inbox records and the user in a PostgreSQL transaction; FK cascades remove owned rows.
6. Retain the tombstone for at least 90 days after confirmed cleanup. PostgreSQL backups currently have a 30-day retention; the longer ledger period provides a restore/recovery buffer.
7. Before a PostgreSQL backup is restored into service, replay deletion tombstones against the restored database and MinIO. Re-delete any restored objects and re-apply hard deletes for tombstoned users before opening traffic.

The deletion ledger needs durable storage and access controls independent of the primary PostgreSQL backup lifecycle. It is not a new table in the main application schema.

## 8. Orphan reconciliation and operations

A scheduled reconciler compares objects in the three buckets against live references in PostgreSQL:
- audio bucket: `jobs.audio_object_key`;
- artifacts bucket: `job_artifacts.object_key`;
- avatars bucket: `profiles.avatar_object_key`.

Only objects older than 24 hours with no live DB reference are eligible for deletion. The grace period prevents deleting an object uploaded just before its metadata transaction/event is committed. The reconciler must use paginated listing, bounded batches, metrics and structured failure logs; it must not delete an object when DB reference lookup is unavailable.

Monitor at minimum: object count/bytes per bucket, orphan count/age, cleanup queue depth/oldest age, deletion failures/retries, multipart uploads older than the threshold, and account deletions pending. Alert on sustained cleanup backlog or any account deletion stuck beyond the operational SLO.

## 9. Backup and recovery

Object data must be backed up or replicated independently of PostgreSQL metadata. Object backup retention must be at least as long as the 30-day PostgreSQL backup window, and restore procedures must restore compatible object data and database references. The deletion ledger is replayed after restore as described above. A backup restore test must include a sample account deletion tombstone and verify that deleted users/objects do not reappear.

## 10. Explicit MVP exclusions

- No automatic age-based expiry for original audio, completed/failed Job artifacts or avatars.
- No public buckets or permanent public URLs.
- No object versioning.
- No automatic deletion of a source audio object while any Job references it.
- No user-configurable retention periods or lifecycle tiers.
