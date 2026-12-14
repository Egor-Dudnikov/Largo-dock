"""Run from any directory with Python 3, PyYAML, jsonschema and openapi-spec-validator."""
import json
from pathlib import Path

import yaml
from jsonschema import Draft202012Validator, FormatChecker
from openapi_spec_validator import validate

root = Path(__file__).resolve().parent
schemas = root / "json_schemas"
api = yaml.safe_load((root.parents[1] / "openapi.yml").read_text(encoding="utf-8"))
schema = json.loads((schemas / "mvp-v2.schema.json").read_text(encoding="utf-8"))
Draft202012Validator.check_schema(schema)
for name, definition in schema["$defs"].items():
    expected = json.loads(json.dumps(definition).replace("#/$defs/", "#/components/schemas/"))
    assert api["components"]["schemas"][name] == expected, name

examples = json.loads((schemas / "examples/audio-contracts-v2.json").read_text(encoding="utf-8"))
for case in examples["cases"]:
    validator = Draft202012Validator(
        {"$defs": schema["$defs"], "$ref": "#/$defs/" + case["definition"]},
        format_checker=FormatChecker(),
    )
    errors = list(validator.iter_errors(case["payload"]))
    assert (not errors) == case["valid"], (case["name"], [e.message for e in errors])
validate(api)
print(f'OK: {len(schema["$defs"])} schemas, {len(examples["cases"])} examples, {len(api["paths"])} paths')

# Cross-check HTTP examples and references that are outside $defs.
def check_http(ref, payload):
    Draft202012Validator(
        {"components": api["components"], "$ref": ref}, format_checker=FormatChecker()
    ).validate(payload)


artifact = json.loads((schemas / "artifact-ref-v1.schema.json").read_text(encoding="utf-8"))
artifact.pop("$schema")
assert artifact == schema["$defs"]["ArtifactRef"]
events = api["paths"]["/jobs/{job_id}/events"]["get"]
sample = events["responses"]["200"]["content"]["text/event-stream"]["example"]
seen = set()
for block in sample.strip().split("\n\n"):
    if block.startswith(":"):
        continue
    fields = dict(line.split(": ", 1) for line in block.splitlines())
    event = fields["event"]
    seen.add(event)
    check_http(events["x-sse-events"][event]["$ref"], json.loads(fields["data"]))
assert {"snapshot", "progress", "completed"} <= seen

finalize = api["paths"]["/training/sessions/{session_id}/finalize"]["post"]
conflict = finalize["responses"]["409"]["content"]["application/problem+json"]
check_http(conflict["schema"]["$ref"], conflict["example"])
assert conflict["example"]["missing_ranges"]
for name in ["Job", "JobProgressEvent"]:
    assert "stage" in api["components"]["schemas"][name]["required"]
assert schema["$defs"]["ArtifactRef"]["properties"]["size_bytes"]["minimum"] == 1
print("OK: ArtifactRef, SSE, stage and finalize conflict")
