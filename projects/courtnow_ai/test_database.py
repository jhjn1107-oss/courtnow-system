"""CourtNow local PostgreSQL API connection smoke test."""

import os
import httpx
from dotenv import load_dotenv

load_dotenv()


def main() -> None:
    api_url = os.getenv("COURTNOW_API_URL", "http://127.0.0.1:8000")
    internal_key = os.getenv("INTERNAL_API_KEY", "")
    with httpx.Client(
        base_url=api_url,
        headers={"X-Internal-Key": internal_key},
        timeout=5.0,
    ) as client:
        health = client.get("/health")
        health.raise_for_status()
        gyms = client.get("/api/gyms")
        gyms.raise_for_status()
        print("API:", health.json())
        print("gyms:", len(gyms.json()))


if __name__ == "__main__":
    main()
