# Largo — JSONB contracts (MVP)

All contracts are versioned and validated by Go before persistence. Python produces the Tab document; React consumes it and produces training results. PostgreSQL stores the validated JSONB payloads. The JSON Schema files in `json_schemas/` are the normative structural contracts.

## Versioning

- `tabs.content` uses `tab-content-v1.schema.json`; its root `schema_version` must equal the `tabs.schema_version` column.
- `tabs.tuning` is nullable. When present, it uses `tab-tuning-v1.schema.json` and has its own `schema_version`.
- `training_sessions.note_results` uses `training-note-results-v1.schema.json`.
- `training_sessions.segment_results` is nullable; when present, it uses `training-segment-results-v1.schema.json`. Both training arrays use the `training_sessions.schema_version` column.
- A breaking contract change increments the relevant version. Go rejects unsupported versions rather than silently interpreting them. Old readers must not reinterpret a newer payload.
- The training API request contains `tab_id`, `duration_sec`, `schema_version`, `note_results`, and optional `segment_results`. The authenticated principal supplies `user_id`; Go/PostgreSQL generates the session ID. Go computes `accuracy`; it is not accepted as a trusted client field.

## Tab content v1

The root document contains:
- `schema_version`: currently 1.
- `time_signature`: numerator and denominator.
- `measures`: ordered measures, each with a 1-based `number` and arrays of `notes`, `chords`, and `strumming`.

All event `beat` and `duration_beats` values are measured in quarter-note beats relative to the beginning of their measure. Fractional values are allowed for subdivisions and tuplets. The measure length in quarter-note beats is `numerator * 4 / denominator`. Go validates that event positions and durations fit within the containing measure, measure numbers are unique and contiguous, and event IDs are unique across the document.

Each note has a stable `id`, string/fret position, MIDI pitch, musical role, and confidence. String numbering is 1-based from the thinnest/highest-pitched string to the thickest/lowest-pitched string. `pitch_midi` must agree with the open-string pitch, fret, and capo in the tuning. Techniques are optional annotations; MVP values are `hammer_on`, `pull_off`, `bend`, `slide`, and `dead_note`.

Chord events carry a display symbol. Strumming events carry direction, muted/accented flags, and confidence. Lyrics and editing metadata are not part of this MVP contract.

## Tuning v1

`strings` lists the open tuning for each string. `open_pitch_midi` is the authoritative pitch for calculations; `open_note` is a display label. `capo_fret` defaults to 0. Standard six-string guitar tuning is ordered string 1 to 6: E4, B3, G3, D3, A2, E2 (MIDI 64, 59, 55, 50, 45, 40).

Go validates unique string numbers and that every note's string number exists in the tuning. The contract supports 4–12 strings so the format is not hard-wired to one guitar configuration.

## Training note results v1

One result is stored for every expected playable note in the Tab, including missed notes. `note_id` references the stable note ID in `tabs.content`.

- `status` is one of `correct`, `wrong_pitch`, `missed`, `bad_timing`.
- `expected_pitch_midi` and `expected_time_ms` describe the reference note.
- Played pitch/time and both deviations are null for `missed`; otherwise they are numeric.
- `time_deviation_ms = played_time_ms - expected_time_ms`.
- `pitch_deviation_cents` is signed: played pitch minus expected pitch.
- All timestamps are relative to the beginning of Tab playback, not wall-clock time. Expected note time is derived from the note's measure/beat position, Tab BPM, and the active playback-rate setting. Training is unavailable when `tabs.bpm` is NULL because the v1 contract has no variable-tempo map.

The four statuses are mutually exclusive. Classification priority is: `missed` when no matched onset exists; otherwise `wrong_pitch` when pitch is outside the configured tolerance; otherwise `bad_timing` when timing is outside the configured tolerance; otherwise `correct`. When both pitch and timing are wrong, `wrong_pitch` is the primary status while both measured deviations are retained.

## Training segment results v1

Each item summarizes a contiguous range of measures. Measures are 1-based and inclusive. Counts partition the segment's expected notes:
`total_notes = correct_count + wrong_pitch_count + missed_count + bad_timing_count`.
Segment accuracy is `correct_count / total_notes * 100`. The top-level `training_sessions.accuracy` is calculated by Go using the same formula across all expected notes in the session, not as an average of segment percentages. The client must not be trusted to supply this aggregate: Go derives it from validated `note_results`. Go also derives/validates segment counts and accuracy against the Tab and note results.

## Validation and ownership

Go validates JSON Schema and semantic constraints (unique IDs, measure boundaries, tuning consistency, note references, count arithmetic) before inserting. Go derives the persisted overall accuracy from note statuses rather than trusting a client-supplied aggregate. JSON Schema handles shape and primitive ranges; cross-field and cross-document rules are enforced in Go. The frontend is not trusted as the validation boundary.

`tabs.tuning` is required for a generated guitar Tab in MVP even though the database column remains nullable for compatibility with legacy/imported data. If absent, the Tab is not eligible for fretboard rendering or note-accurate training until a valid tuning is supplied.
