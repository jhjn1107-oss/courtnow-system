"""Small Firestore-shaped adapter backed by the CourtNow local REST API."""

from __future__ import annotations

import json
import os
from typing import Any

import httpx
from dotenv import load_dotenv

load_dotenv()


class ApiDatabase:
    def __init__(self) -> None:
        self.client = httpx.Client(
            base_url=os.getenv("COURTNOW_API_URL", "http://127.0.0.1:8000"),
            headers={"X-Internal-Key": os.getenv("INTERNAL_API_KEY", "")},
            timeout=5.0,
        )
        self.client.get("/health").raise_for_status()

    def collection(self, name: str) -> "Collection":
        return Collection(self, name)


class Document:
    def __init__(self, db: ApiDatabase, collection: str, doc_id: str, parent_id: str | None = None,
                 data: dict[str, Any] | None = None) -> None:
        self.db = db
        self.collection_name = collection
        self.id = doc_id
        self.parent_id = parent_id
        self._data = data

    @property
    def exists(self) -> bool:
        return self._data is not None

    @property
    def path(self) -> str:
        if self.collection_name == "gyms":
            return f"/api/gyms/{self.id}"
        return f"/api/gyms/{self.parent_id}/queue/{self.id}"

    def get(self) -> "Document":
        response = self.db.client.get(self.path)
        if response.status_code == 404:
            self._data = None
            return self
        response.raise_for_status()
        self._data = response.json()["data"]
        return self

    def to_dict(self) -> dict[str, Any]:
        return dict(self._data or {})

    def update(self, data: dict[str, Any]) -> None:
        response = self.db.client.patch(self.path, json={"data": data})
        response.raise_for_status()
        self._data = response.json()["data"]

    def collection(self, name: str) -> "Collection":
        if self.collection_name != "gyms" or name != "queue":
            raise ValueError("Only gyms/{id}/queue is supported")
        return Collection(self.db, "queue", self.id)


class Collection:
    def __init__(self, db: ApiDatabase, name: str, parent_id: str | None = None) -> None:
        self.db = db
        self.name = name
        self.parent_id = parent_id
        self.filters: list[tuple[str, Any]] = []
        self.max_results: int | None = None

    @property
    def path(self) -> str:
        if self.name == "gyms":
            return "/api/gyms"
        return f"/api/gyms/{self.parent_id}/queue"

    def document(self, doc_id: str) -> Document:
        return Document(self.db, self.name, doc_id, self.parent_id)

    def stream(self) -> list[Document]:
        return self.get()

    def where(self, field: str, operator: str, value: Any) -> "Collection":
        if operator != "==":
            raise ValueError("Only equality filters are supported")
        self.filters.append((field, value))
        return self

    def limit(self, value: int) -> "Collection":
        self.max_results = value
        return self

    def get(self) -> list[Document]:
        response = self.db.client.get(self.path)
        response.raise_for_status()
        rows = response.json()
        for field, expected in self.filters:
            rows = [row for row in rows if row["data"].get(field) == expected]
        if self.max_results is not None:
            rows = rows[:self.max_results]
        return [Document(self.db, self.name, row["id"], self.parent_id, row["data"]) for row in rows]


def connect() -> ApiDatabase:
    return ApiDatabase()

