"""Per-camera state that is never restored from an earlier process."""

from dataclasses import dataclass


@dataclass
class CourtObservation:
    entry_samples: int = 3
    person_exit_seconds: float = 3.0
    empty_seconds: float = 30.0
    confirmed_count: int = 0
    observation: str = "unknown"
    reason: str = "starting"
    _entry_count: int = 0
    _entry_streak: int = 0
    _lower_since: float | None = None
    _zero_since: float | None = None
    _last_sample: float | None = None
    _occupancy: str | None = None
    occlusion_seconds: float = 30.0
    _uncertain_since: float | None = None
    _recovering: bool = False

    def unknown(self, reason: str) -> bool:
        changed = self.observation != "unknown" or self.reason != reason
        self.observation = "unknown"
        self.reason = reason
        self.confirmed_count = 0
        self._entry_count = 0
        self._entry_streak = 0
        self._lower_since = None
        self._zero_since = None
        self._last_sample = None
        self._occupancy = None
        self._uncertain_since = None
        self._recovering = False
        return changed

    @property
    def occupancy(self):
        return self._occupancy if self.observation == "active" else None

    @property
    def counts_valid(self):
        return self.observation == "active" and self.reason == ""

    def uncertain(self, now: float) -> None:
        """Hold an already occupied court briefly; never invent a person count."""
        if self._last_sample is not None and now < self._last_sample:
            raise ValueError("Invalid observation time")
        if self._last_sample is not None and now - self._last_sample > 3.0:
            self.unknown("sample_gap")
        self._last_sample = now
        self._zero_since = self._lower_since = None
        self._entry_count = self._entry_streak = 0
        if self._occupancy not in ("occupied", "playing"):
            self.unknown("feet_uncertain")
            return
        if self._uncertain_since is None:
            self._uncertain_since = now
        if now - self._uncertain_since >= self.occlusion_seconds:
            self.unknown("feet_uncertain")
            return
        self._recovering = True
        self.observation, self.reason = "active", "feet_occluded"

    def observe(self, count: int, now: float) -> str | None:
        """Confirm occupancy categories, never exact fluctuating head counts."""
        if type(count) is not int or count < 0 or (self._last_sample is not None and now < self._last_sample):
            raise ValueError("Invalid observation")
        if self._last_sample is not None and now - self._last_sample > 3.0:
            self.unknown("sample_gap")
        self._last_sample = now
        category = 0 if count == 0 else (1 if count < 4 else 2)
        if self._recovering:
            if now - self._uncertain_since >= self.occlusion_seconds:
                self.unknown("feet_uncertain")
                self._last_sample = now
            else:
                if category == self._entry_count:
                    self._entry_streak += 1
                else:
                    self._entry_count, self._entry_streak = category, 1
                self._zero_since = None
                if self._entry_streak < self.entry_samples:
                    self.reason = "feet_recovering"
                    return None
                self._recovering = False
                self._uncertain_since = None
                # The normal path below counts this third sample exactly once.
                self._entry_streak -= 1
                self.reason = ""
        if category == self._entry_count:
            self._entry_streak += 1
        else:
            self._entry_count, self._entry_streak = category, 1
        if count == 0:
            if self._zero_since is None:
                self._zero_since = now
            target = "empty" if now - self._zero_since >= self.empty_seconds else None
        else:
            self._zero_since = None
            if count < 4 and self._entry_streak >= self.entry_samples:
                # Valid counts do not imply a four-player game has started.
                # Preserve occupancy; only thirty seconds of zero clears it.
                self.observation, self.reason = "active", ""
                self.confirmed_count = count
                return None
            target = "playing" if count >= 4 and self._entry_streak >= self.entry_samples else None
        if target is None:
            if self._occupancy is None:
                self.observation, self.reason = "unknown", "confirming"
            return None
        self.observation, self.reason = "active", ""
        self.confirmed_count = count
        if target != self._occupancy:
            self._occupancy = target
            return target
        return None
