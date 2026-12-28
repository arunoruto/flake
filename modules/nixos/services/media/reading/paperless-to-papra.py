"""Copy documents from a paperless-ngx export into a Papra organization.

Reads the export's manifest.json (document_exporter's format) and, for each
selected document, uploads the original file and carries over what Papra can
hold: title, date, notes and tags, plus correspondent and document type as
select custom properties. Documents are matched by the SHA-256 of their
original, which paperless and Papra both record, so running it again only
fills in what is missing and never uploads a document twice.
"""

import argparse
import getpass
import hashlib
import json
import mimetypes
import os
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

CORRESPONDENT = "Correspondent"
DOCUMENT_TYPE = "Document type"
NOTES_MAX = 2048


class PapraError(Exception):
    pass


class Papra:
    def __init__(self, url, organization, api_key, dry_run):
        self.base = f"{url.rstrip('/')}/api/organizations/{organization}"
        self.api_key = api_key
        self.dry_run = dry_run

    def request(self, method, path, body=None, data=None, content_type=None):
        headers = {"Authorization": f"Bearer {self.api_key}"}
        if body is not None:
            data = json.dumps(body).encode()
            content_type = "application/json"
        if content_type:
            headers["Content-Type"] = content_type
        req = urllib.request.Request(
            self.base + path, data=data, method=method, headers=headers
        )
        try:
            with urllib.request.urlopen(req) as resp:
                raw = resp.read()
        except urllib.error.HTTPError as err:
            detail = err.read().decode(errors="replace")
            raise PapraError(f"{method} {path}: {err.code} {detail}") from None
        return json.loads(raw) if raw else None

    def write(self, method, path, body=None, **kwargs):
        """A request that changes something; skipped in a dry run."""
        if self.dry_run:
            return None
        return self.request(method, path, body, **kwargs)

    def documents(self):
        docs, page = [], 0
        while True:
            query = urllib.parse.urlencode({"pageIndex": page, "pageSize": 100})
            batch = self.request("GET", f"/documents?{query}")["documents"]
            docs += batch
            if len(batch) < 100:
                return docs
            page += 1

    def upload(self, path, file_name, mime_type):
        boundary = uuid.uuid4().hex
        quoted = file_name.replace('"', "%22")
        data = b"".join(
            [
                f"--{boundary}\r\n".encode(),
                (
                    'Content-Disposition: form-data; name="file"; '
                    f'filename="{quoted}"\r\n'
                ).encode(),
                f"Content-Type: {mime_type}\r\n\r\n".encode(),
                path.read_bytes(),
                f"\r\n--{boundary}--\r\n".encode(),
            ]
        )
        return self.write(
            "POST",
            "/documents",
            data=data,
            content_type=f"multipart/form-data; boundary={boundary}",
        )


def load_export(directory):
    manifest = json.loads((directory / "manifest.json").read_text())
    by_model = {}
    for entry in manifest:
        by_model.setdefault(entry["model"], []).append(entry)

    def names(model):
        return {e["pk"]: e["fields"] for e in by_model.get(model, [])}

    notes = {}
    for note in by_model.get("documents.note", []):
        fields = note["fields"]
        if fields.get("deleted_at"):
            continue
        notes.setdefault(fields["document"], []).append(fields)

    documents = [
        d
        for d in by_model.get("documents.document", [])
        if not d["fields"].get("deleted_at")
        and not d["fields"].get("root_document")
    ]
    return {
        "documents": documents,
        "tags": names("documents.tag"),
        "correspondents": names("documents.correspondent"),
        "document_types": names("documents.documenttype"),
        "notes": notes,
    }


def select(export, args):
    tag_ids = {
        pk for pk, t in export["tags"].items() if t["name"] in set(args.tag)
    }
    missing = set(args.tag) - {export["tags"][pk]["name"] for pk in tag_ids}
    if missing:
        known = ", ".join(sorted(t["name"] for t in export["tags"].values()))
        sys.exit(f"Unknown paperless tag(s): {', '.join(missing)}. "
                 f"Known: {known}")
    chosen = []
    for doc in export["documents"]:
        fields = doc["fields"]
        if (
            args.all
            or doc["pk"] in args.id
            or tag_ids & set(fields.get("tags", []))
        ):
            chosen.append(doc)
    # Oldest first, so of several paperless copies of one file the original
    # (usually the one with the metadata) is the one Papra's document gets.
    return sorted(chosen, key=lambda d: d["pk"])


def notes_text(entries):
    entries = sorted(entries, key=lambda n: n.get("created") or "")
    text = "\n\n".join(n["note"].strip() for n in entries if n.get("note"))
    if len(text) > NOTES_MAX:
        print(f"    notes cut to {NOTES_MAX} characters", file=sys.stderr)
        text = text[: NOTES_MAX - 1] + "…"
    return text


def ensure_tag(papra, tags_by_name, name, color):
    if name in tags_by_name:
        return tags_by_name[name]
    print(f"  + tag {name}")
    body = {"name": name, "color": (color or "#808080").upper()}
    created = papra.write("POST", "/tags", body)
    tag = created["tag"] if created else {"id": f"<new {name}>", "name": name}
    tags_by_name[name] = tag
    return tag


def ensure_select(papra, definitions, name, wanted):
    """A select property holding at least the wanted option names."""
    definition = definitions.get(name)
    if definition is None:
        print(f"  + custom property {name}: {', '.join(sorted(wanted))}")
        body = {
            "type": "select",
            "name": name,
            "options": [{"name": n} for n in sorted(wanted)],
        }
        created = papra.write("POST", "/custom-properties", body)
        if created is None:
            definitions[name] = {"id": None, "name": name, "options": []}
            return definitions[name]
        definition = papra.request(
            "GET", f"/custom-properties/{created['propertyDefinition']['id']}"
        )["definition"]
    else:
        if definition.get("type") != "select":
            sys.exit(f"Papra's custom property {name!r} exists but is not a "
                     "select; rename it or remove it first.")
        have = {o["name"] for o in definition.get("options", [])}
        new = sorted(wanted - have)
        if new:
            print(f"  + {name} options: {', '.join(new)}")
            options = [
                {"id": o["id"], "name": o["name"]}
                for o in definition["options"]
            ] + [{"name": n} for n in new]
            if papra.write(
                "PUT",
                f"/custom-properties/{definition['id']}",
                # The unchanged name rides along: Papra 26.8 answers an
                # options-only update with a 500 ("No values to set").
                {"name": definition["name"], "options": options},
            ):
                definition = papra.request(
                    "GET", f"/custom-properties/{definition['id']}"
                )["definition"]
    definitions[name] = definition
    return definition


def option_id(definition, name):
    for option in definition.get("options", []):
        if option["name"] == name:
            return option["id"]
    return None


def migrate(papra, export, chosen, directory):
    print("Reading Papra's tags, custom properties and documents...")
    tags_by_name = {t["name"]: t for t in papra.request("GET", "/tags")["tags"]}
    definitions = {
        d["name"]: d
        for d in papra.request("GET", "/custom-properties")[
            "propertyDefinitions"
        ]
    }
    by_hash = {d["originalSha256Hash"]: d for d in papra.documents()}

    def wanted(key, table):
        return {
            export[table][d["fields"][key]]["name"]
            for d in chosen
            if d["fields"].get(key)
        }

    properties = {}
    for prop, key, table in (
        (CORRESPONDENT, "correspondent", "correspondents"),
        (DOCUMENT_TYPE, "document_type", "document_types"),
    ):
        names = wanted(key, table)
        if names:
            properties[key] = ensure_select(papra, definitions, prop, names)

    counts = {"uploaded": 0, "existing": 0, "duplicate": 0, "failed": 0}
    # Papra keeps one document per file; which paperless document filled it.
    claimed = {}
    for doc in chosen:
        fields = doc["fields"]
        title = fields["title"]
        print(f"[{doc['pk']}] {title}")
        try:
            path = directory / doc["__exported_file_name__"]
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            if digest != fields["checksum"]:
                raise PapraError(f"{path.name} does not match its checksum")

            if digest in claimed:
                print(f"    same file as [{claimed[digest]}], skipped")
                counts["duplicate"] += 1
                continue
            claimed[digest] = doc["pk"]

            existing = by_hash.get(digest)
            if existing:
                counts["existing"] += 1
                document = existing
            else:
                original = fields.get("original_filename") or path.name
                mime = (
                    fields.get("mime_type")
                    or mimetypes.guess_type(original)[0]
                    or "application/octet-stream"
                )
                print(f"    upload {original}")
                created = papra.upload(path, original, mime)
                counts["uploaded"] += 1
                # A dry run carries on with a stand-in, to show the rest.
                document = (
                    created["document"] if created else {"id": "<new>"}
                )
                document.setdefault("tags", [])
                by_hash[digest] = document
            doc_id = document["id"]

            # The name keeps the original's extension: Papra downloads under it.
            suffix = Path(fields.get("original_filename") or path.name).suffix
            name = title if title.endswith(suffix) else title + suffix
            changes = {}
            if document.get("name") != name:
                changes["name"] = name
            date = fields.get("created")
            if date and (document.get("documentDate") or "")[:10] != date[:10]:
                changes["documentDate"] = date[:10]
            notes = notes_text(export["notes"].get(doc["pk"], []))
            if notes and (document.get("notes") or "") != notes:
                changes["notes"] = notes
            if changes:
                print(f"    set {', '.join(changes)}")
                papra.write("PATCH", f"/documents/{doc_id}", changes)
                document.update(changes)

            have = {t["name"] for t in document.get("tags", [])}
            for tag_pk in fields.get("tags", []):
                tag = export["tags"][tag_pk]
                if tag["name"] in have:
                    continue
                papra_tag = ensure_tag(
                    papra, tags_by_name, tag["name"], tag.get("color")
                )
                print(f"    tag {tag['name']}")
                papra.write(
                    "POST",
                    f"/documents/{doc_id}/tags",
                    {"tagId": papra_tag["id"]},
                )

            current = {
                p["name"]: p.get("value")
                for p in document.get("customProperties", [])
            }
            for key, table in (
                ("correspondent", "correspondents"),
                ("document_type", "document_types"),
            ):
                if not fields.get(key):
                    continue
                definition = properties[key]
                value = export[table][fields[key]]["name"]
                prop_name = definition.get("name", key)
                if (current.get(prop_name) or {}).get("name") == value:
                    continue
                print(f"    {prop_name}: {value}")
                if definition.get("id"):
                    papra.write(
                        "PUT",
                        f"/documents/{doc_id}/custom-properties/"
                        f"{definition['id']}",
                        {"value": option_id(definition, value)},
                    )
        except (PapraError, OSError) as err:
            counts["failed"] += 1
            print(f"    FAILED: {err}", file=sys.stderr)

    print(
        f"\n{len(chosen)} selected: {counts['uploaded']} uploaded, "
        f"{counts['existing']} already in Papra, "
        f"{counts['duplicate']} copies of another, {counts['failed']} failed."
    )
    if papra.dry_run:
        print("Dry run: nothing was changed. Drop --dry-run to apply.")
    return counts["failed"] == 0


def main():
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="The API key is read from PAPRA_API_KEY or asked for. Create "
        "one in Papra (Settings, API keys) with the documents, tags and "
        "custom properties permissions.",
    )
    which = parser.add_argument_group("which documents (at least one)")
    which.add_argument("--tag", action="append", default=[],
                       help="paperless tag; repeat for several")
    which.add_argument("--id", action="append", default=[], type=int,
                       help="paperless document id; repeat for several")
    which.add_argument("--all", action="store_true",
                       help="every document in the export")
    parser.add_argument("--dry-run", action="store_true",
                        help="show what would happen, change nothing")
    parser.add_argument("--list-tags", action="store_true",
                        help="list the export's tags with counts and exit")
    parser.add_argument("--export", type=Path,
                        default=os.environ.get("PAPERLESS_EXPORT_DIR"),
                        help="paperless export directory")
    parser.add_argument("--url", default=os.environ.get("PAPRA_URL"),
                        help="Papra's base URL")
    parser.add_argument("--organization",
                        default=os.environ.get("PAPRA_ORGANIZATION"),
                        help="Papra organization id (org_...)")
    args = parser.parse_args()

    if not args.export:
        parser.error("--export is required")
    export = load_export(args.export)

    if args.list_tags:
        for pk, tag in sorted(export["tags"].items(),
                              key=lambda kv: kv[1]["name"]):
            n = sum(pk in d["fields"].get("tags", [])
                    for d in export["documents"])
            print(f"{n:4}  {tag['name']}")
        untagged = sum(not d["fields"].get("tags")
                       for d in export["documents"])
        print(f"{untagged:4}  (no tag)\n{len(export['documents']):4}  total")
        return

    if not (args.tag or args.id or args.all):
        parser.error("choose documents with --tag, --id or --all")
    if not (args.url and args.organization):
        parser.error("--url and --organization are required")

    chosen = select(export, args)
    if not chosen:
        sys.exit("No documents match.")

    api_key = os.environ.get("PAPRA_API_KEY") or getpass.getpass(
        "Papra API key: "
    )
    papra = Papra(args.url, args.organization, api_key, args.dry_run)
    try:
        ok = migrate(papra, export, chosen, args.export)
    except PapraError as err:
        sys.exit(str(err))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
