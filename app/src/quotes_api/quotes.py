"""In-memory quote catalogue. Kept static on purpose: the service is stateless."""

from __future__ import annotations

from pydantic import BaseModel, Field


class Quote(BaseModel):
    id: int = Field(examples=[1])
    text: str = Field(examples=["Simplicity is prerequisite for reliability."])
    author: str = Field(examples=["Edsger W. Dijkstra"])
    tags: list[str] = Field(default_factory=list, examples=[["reliability", "design"]])


QUOTES: tuple[Quote, ...] = (
    Quote(
        id=1,
        text="Simplicity is prerequisite for reliability.",
        author="Edsger W. Dijkstra",
        tags=["reliability", "design"],
    ),
    Quote(
        id=2,
        text="Premature optimization is the root of all evil.",
        author="Donald Knuth",
        tags=["performance"],
    ),
    Quote(
        id=3,
        text="Adding manpower to a late software project makes it later.",
        author="Fred Brooks",
        tags=["delivery", "teams"],
    ),
    Quote(
        id=4,
        text="Programs must be written for people to read, "
        "and only incidentally for machines to execute.",
        author="Harold Abelson",
        tags=["design", "readability"],
    ),
    Quote(
        id=5,
        text="If it hurts, do it more frequently, and bring the pain forward.",
        author="Jez Humble",
        tags=["delivery", "automation"],
    ),
    Quote(
        id=6,
        text="There are only two hard things in Computer Science: "
        "cache invalidation and naming things.",
        author="Phil Karlton",
        tags=["design", "humor"],
    ),
    Quote(
        id=7,
        text="Hope is not a strategy.",
        author="Traditional SRE saying",
        tags=["operations", "reliability"],
    ),
    Quote(
        id=8,
        text="Make it work, make it right, make it fast.",
        author="Kent Beck",
        tags=["design", "performance"],
    ),
    Quote(
        id=9,
        text="Testing shows the presence, not the absence of bugs.",
        author="Edsger W. Dijkstra",
        tags=["testing"],
    ),
    Quote(
        id=10,
        text="The most effective debugging tool is still careful thought, "
        "coupled with judiciously placed print statements.",
        author="Brian Kernighan",
        tags=["debugging"],
    ),
)

_BY_ID: dict[int, Quote] = {quote.id: quote for quote in QUOTES}


def get_quote(quote_id: int) -> Quote | None:
    return _BY_ID.get(quote_id)


def search_quotes(author: str | None = None, tag: str | None = None) -> list[Quote]:
    results = list(QUOTES)
    if author:
        needle = author.casefold()
        results = [q for q in results if needle in q.author.casefold()]
    if tag:
        wanted = tag.casefold()
        results = [q for q in results if wanted in (t.casefold() for t in q.tags)]
    return results
