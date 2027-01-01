"""MCP server that lets Hermes file a mail from Mail-Archiver in Paperless.

The model only passes IDs: the documents go from one service to the other without
being read by it. There is no tool to change or delete anything.
"""

import asyncio
import logging
import os
from typing import Any

import httpx
from mcp.server.mcpserver import MCPServer
from mcp.server.mcpserver.exceptions import ToolError

MAX_BYTES = 50_000_000
# Added to everything that is filed here, and so the way to find and check it.
REVIEW_TAG = os.environ["REVIEW_TAG"]

# It logs every address, and with it what was searched for.
logging.getLogger("httpx").setLevel(logging.WARNING)

server = MCPServer("paperless")
mail = httpx.AsyncClient(
    base_url=os.environ["MAIL_ARCHIVER_URL"],
    headers={"Authorization": f"Bearer {os.environ['MAIL_ARCHIVER_KEY']}"},
    timeout=60,
)
paperless = httpx.AsyncClient(
    base_url=os.environ["PAPERLESS_URL"],
    headers={"Authorization": f"Token {os.environ['PAPERLESS_TOKEN']}"},
    timeout=60,
)


def checked(response: httpx.Response) -> httpx.Response:
    """Passes the reason of a refusal on, which the model does not see otherwise."""
    if not response.is_success:
        path = response.request.url.path
        raise ToolError(f"{path}: {response.status_code} {response.text[:300]}")
    return response


async def get(client: httpx.AsyncClient, path: str, **params: Any) -> httpx.Response:
    return checked(await client.get(path, params=params))


async def names(kind: str) -> dict[str, int]:
    """The IDs of all tags or document types, by name."""
    found = (await get(paperless, f"api/{kind}/", page_size=1000)).json()["results"]
    return {entry["name"]: entry["id"] for entry in found}


def pick(wanted: str, known: dict[str, int], what: str) -> int:
    for name, number in known.items():
        if name.casefold() == wanted.casefold():
            return number
    raise ToolError(f"There is no {what} {wanted!r}. Choose from: {sorted(known)}")


@server.tool()
async def list_labels() -> dict[str, list[str]]:
    """List the tags and document types of Paperless. Others cannot be used."""
    return {
        "tags": sorted(await names("tags")),
        "document_types": sorted(await names("document_types")),
    }


@server.tool()
async def search_documents(
    query: str = "", tag: str = "", year: int = 0, limit: int = 20
) -> dict[str, Any]:
    """Search the documents in Paperless, newest first.

    query searches title and text, tag limits it to documents with that tag,
    and year to those dated in that year.
    Use it to check whether a document is already there.
    """
    tags, types = await asyncio.gather(names("tags"), names("document_types"))
    params: dict[str, Any] = {
        "page_size": max(1, min(limit, 50)),
        "ordering": "-created",
        "fields": "id,title,created,tags,document_type",
    }
    if query:
        params["query"] = query
    if tag:
        params["tags__id__all"] = pick(tag, tags, "tag")
    if year:
        params["created__year"] = year
    found = (await get(paperless, "api/documents/", **params)).json()
    tag_names = {number: name for name, number in tags.items()}
    type_names = {number: name for name, number in types.items()}
    return {
        "total": found["count"],
        "documents": [
            {
                "id": document["id"],
                "title": document["title"],
                "created": document["created"],
                "tags": [tag_names.get(number, "?") for number in document["tags"]],
                "document_type": type_names.get(document["document_type"]),
            }
            for document in found["results"]
        ],
    }


async def outcome(task: str) -> str:
    """What became of an upload, as Paperless only accepts it at first."""
    for _ in range(45):
        found = (await get(paperless, "api/tasks/", task_id=task)).json()["results"]
        if found and found[0]["status"] in ("success", "failure"):
            result = found[0].get("result_data")
            ids = found[0].get("related_document_ids")
            return f"{found[0]['status']}, document {ids}: {result}"
        await asyncio.sleep(2)
    return "not finished yet, so search for it later before you call it filed"


@server.tool()
async def file_mail(
    email_id: int,
    subject: str,
    title: str,
    tags: list[str],
    attachment_ids: list[int],
    document_type: str = "",
) -> dict[str, Any]:
    """File a mail or its attachments in Paperless. The user has to confirm it.

    subject has to be the subject of the mail, as a check that email_id is right.
    attachment_ids come from get_email. Leave them empty to file the mail itself,
    for example if the invoice is in its text. tags and document_type have to exist,
    see list_labels. title is short and says what it is and from whom.

    Paperless reads the date from the document. If the document is for the taxes of
    another year than that date, the title has to end with the tax year, for example
    "Lohnsteuerbescheinigung 2026" for one that is dated 2027.
    """
    found = (await get(mail, f"api/v1/emails/{email_id}")).json()
    if found["subject"].strip().casefold() != subject.strip().casefold():
        raise ToolError(
            f"Mail {email_id} has the subject {found['subject']!r}, not {subject!r}."
        )
    attachments = {entry["id"]: entry["fileName"] for entry in found["attachments"]}
    for number in attachment_ids:
        if number not in attachments:
            raise ToolError(f"The mail only has the attachments {attachments}.")

    known = await names("tags")
    data: dict[str, Any] = {
        "tags": sorted({pick(tag, known, "tag") for tag in [*tags, REVIEW_TAG]})
    }
    if document_type:
        data["document_type"] = pick(
            document_type, await names("document_types"), "document type"
        )

    sources = [
        (f"api/v1/emails/{email_id}/attachments/{number}", attachments[number])
        for number in dict.fromkeys(attachment_ids)
    ] or [(f"api/v1/emails/{email_id}/eml", f"mail-{email_id}.eml")]
    filed = {}
    for path, name in sources:
        content = (await get(mail, path)).content
        if len(content) > MAX_BYTES:
            filed[name] = "not filed, it is too large"
            continue
        # Several documents with one title could not be told apart.
        data["title"] = (title if len(sources) == 1 else f"{title} ({name})")[:128]
        task = checked(
            await paperless.post(
                "api/documents/post_document/",
                data=data,
                files={"document": (name, content)},
            )
        )
        filed[name] = await outcome(task.json())
    return {"sender": found["from"], "subject": found["subject"], "filed": filed}


if __name__ == "__main__":
    server.run()
