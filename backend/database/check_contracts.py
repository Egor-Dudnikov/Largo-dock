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
