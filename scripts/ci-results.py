#!/usr/bin/env python3
"""Keep native case activities and every attachment readable after the runner exits."""
import argparse
import json
from pathlib import Path
import subprocess


def command(*arguments):
    return subprocess.run(
        ["xcrun", "xcresulttool", *map(str, arguments)],
        check=True, stdout=subprocess.PIPE, text=True, timeout=120,
    ).stdout


def document(raw):
    value = json.loads(raw)
    if not isinstance(value, dict) or not value:
        raise ValueError("xcresulttool returned no native result document")
    return value


def cases(nodes):
    if not isinstance(nodes, list):
        raise ValueError("Native test node children are not a list")
    for node in nodes:
        if not isinstance(node, dict):
            raise ValueError("Native test node is not an object")
        if "nodeType" in node and (not isinstance(node["nodeType"], str) or not node["nodeType"].strip()):
            raise ValueError("Native test node has an invalid type")
        if "nodeType" not in node and "children" not in node:
            raise ValueError("Native test node has no type or children")
        if node.get("nodeType") == "Test Case":
            identifier = node.get("nodeIdentifier")
            if not isinstance(identifier, str) or not identifier.strip():
                raise ValueError("Native test case has no identifier")
            yield identifier
        if "children" in node:
            yield from cases(node["children"])


def activity_document(raw, identifier):
    value = document(raw)
    if value.get("testIdentifier") != identifier:
        raise ValueError("Native activity document belongs to another case")
    runs = value.get("testRuns")
    if not isinstance(runs, list) or not runs:
        raise ValueError("Native activity document has no test runs")

    def activities(items):
        if not isinstance(items, list):
            raise ValueError("Native activity list is malformed")
        for item in items:
            if not isinstance(item, dict) or not isinstance(item.get("title"), str):
                raise ValueError("Native activity has no title")
            if "childActivities" in item:
                activities(item["childActivities"])

    for run in runs:
        if not isinstance(run, dict) or "activities" not in run:
            raise ValueError("Native test run has no activities")
        activities(run["activities"])


def attachment_manifest(raw):
    value = json.loads(raw)
    if not isinstance(value, list):
        raise ValueError("Native attachment manifest is not a list")
    for record in value:
        if not isinstance(record, dict) or not isinstance(record.get("attachments"), list):
            raise ValueError("Native attachment manifest record is malformed")
        for attachment in record["attachments"]:
            if not isinstance(attachment, dict) or not isinstance(attachment.get("exportedFileName"), str):
                raise ValueError("Native attachment has no exported filename")
            if not attachment["exportedFileName"]:
                raise ValueError("Native attachment has an empty exported filename")
    return value


def export(bundle, output):
    if not bundle.is_dir() or bundle.suffix != ".xcresult":
        raise ValueError("Native result bundle is missing")
    raw = command("get", "test-results", "tests", "--path", bundle)
    tree = document(raw)
    if not isinstance(tree.get("testNodes"), list):
        raise ValueError("Native result has no test tree")
    identifiers = list(cases(tree["testNodes"]))
    if len(set(identifiers)) != len(identifiers):
        raise ValueError("Native result has duplicate case identifiers")
    output.mkdir(parents=True, exist_ok=False)
    command("export", "attachments", "--path", bundle, "--output-path", output)
    manifest = output / "manifest.json"
    if not manifest.is_file():
        raise ValueError("Native attachment export has no manifest")
    records = attachment_manifest(manifest.read_text(encoding="utf-8"))
    for record in records:
        for attachment in record["attachments"]:
            file = output / attachment["exportedFileName"]
            file.resolve().relative_to(output.resolve())
            if not file.is_file():
                raise ValueError("Native attachment manifest names a missing file")
    metadata = output / "native-metadata"
    (metadata / "activities").mkdir(parents=True)
    (metadata / "tests.json").write_text(raw, encoding="utf-8")
    index = []
    for number, identifier in enumerate(identifiers):
        activity = command("get", "test-results", "activities", "--path", bundle, "--test-id", identifier)
        activity_document(activity, identifier)
        filename = f"activities/{number:04}.json"
        (metadata / filename).write_text(activity, encoding="utf-8")
        index.append({"identifier": identifier, "file": filename})
    (metadata / "index.json").write_text(
        json.dumps({"bundle": str(bundle.resolve()), "metadata": str((metadata / "index.json").resolve()),
                    "cases": index}, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )
    print(f"Exported {len(identifiers)} actual native cases and their attachment manifest.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    export(args.bundle, args.output)


if __name__ == "__main__":
    main()
