"""API tests use a fresh in-memory SQLite database, never project PostgreSQL.

Run: python -B -m unittest test_demo_mode -v
PostgreSQL row locking/concurrency is deliberately outside this test's scope.
"""
import asyncio
import copy
import os
import time
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import AsyncMock, patch

# Set every connection/auth value before api_server loads .env. No real DB is used.
os.environ.update(DATABASE_URL="sqlite://", ADMIN_PASSWORD="demo-test-password",
                  TOKEN_SECRET="demo-test-secret", INTERNAL_API_KEY="demo-test-key",
                  COURTNOW_DEMO_MODE="1")

from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.ext.compiler import compiles
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

import api_server as api


@compiles(JSONB, "sqlite")
def sqlite_json_type(element, compiler, **kwargs):
    return "JSON"


class DemoModeTests(unittest.TestCase):
    def setUp(self):
        api.DEMO_MODE = True
        self.engine = create_engine("sqlite://", connect_args={"check_same_thread": False},
                                    poolclass=StaticPool)
        api.engine = self.engine
        api.SessionLocal = sessionmaker(self.engine, expire_on_commit=False)
        api.Base.metadata.create_all(self.engine)  # This engine is SQLite in memory.
        self.data = {
            "name": "Exhibition fixture", "courtCount": 6,
            "courtStatus": [0, 1, 0, 0, 0, 0],
            "courtTickets": {"1": "existing-ticket"},
            "courtObservation": {str(i): {"status": "active", "reason": "", "personCount": 0, "lastSeen": time.time()}
                                 for i in range(6)},
        }
        self.hidden = [
            {"id": "hidden-called", "courtIndex": 1, "number": 1,
             "ticketNumber": "existing-ticket", "status": "called",
             "calledAt": (datetime.now(timezone.utc) - timedelta(hours=1)).isoformat()},
            {"id": "hidden-waiting", "courtIndex": 5, "number": 2,
             "ticketNumber": "existing-waiting", "status": "waiting"},
        ]
        with api.SessionLocal.begin() as session:
            session.add(api.Gym(id="gym", data=copy.deepcopy(self.data)))
            for item in self.hidden:
                session.add(api.QueueItem(id=item["id"], gym_id="gym", data=copy.deepcopy(item)))
        self.client = TestClient(api.app)  # No context => no production lifespan/worker.
        token = self.client.post("/api/admin/login", json={"password": "demo-test-password"}).json()["token"]
        self.admin = {"Authorization": f"Bearer {token}"}

    def tearDown(self):
        self.client.close()
        self.engine.dispose()

    def gym(self):
        with api.SessionLocal() as session:
            return copy.deepcopy(session.get(api.Gym, "gym").data)

    def set_gym(self, **updates):
        with api.SessionLocal.begin() as session:
            row = session.get(api.Gym, "gym")
            row.data = {**row.data, **copy.deepcopy(updates)}

    def queue(self):
        with api.SessionLocal() as session:
            return {row.id: copy.deepcopy(row.data) for row in session.scalars(select(api.QueueItem)).all()}

    def reserve(self, index):
        return self.client.post("/api/gyms/gym/reservations",
                                json={"courtIndex": index, "ticketNumber": "test-ticket"})

    def test_duplicate_ticket_numbers_create_separate_reservations(self):
        first = self.reserve(0).json()['queueItem']
        second = self.reserve(0).json()['queueItem']
        self.assertNotEqual(first['id'], second['id'])
        self.assertEqual(first['data']['ticketNumber'], second['data']['ticketNumber'])
        self.assertEqual(first['data']['status'], 'called')
        self.assertEqual(second['data']['status'], 'waiting')

    def test_cancel_called_ticket_calls_next_and_then_frees_court(self):
        first = self.reserve(0).json()['queueItem']['id']
        second = self.reserve(0).json()['queueItem']['id']
        response = self.client.patch(f'/api/gyms/gym/queue/{first}',
            headers=self.admin, json={'data': {'status': 'cancelled'}})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.queue()[first]['status'], 'cancelled')
        self.assertEqual(self.queue()[second]['status'], 'called')
        self.assertEqual(self.gym()['courtStatus'][0], 1)
        response = self.client.patch(f'/api/gyms/gym/queue/{second}',
            headers=self.admin, json={'data': {'status': 'cancelled'}})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.gym()['courtStatus'][0], 0)
        self.assertNotIn('0', self.gym()['courtTickets'])

    def test_cancel_waiting_ticket_preserves_called_ticket(self):
        first = self.reserve(0).json()['queueItem']['id']
        second = self.reserve(0).json()['queueItem']['id']
        self.client.patch(f'/api/gyms/gym/queue/{second}', headers=self.admin,
                          json={'data': {'status': 'cancelled'}})
        self.assertEqual(self.queue()[first]['status'], 'called')
        self.assertEqual(self.gym()['courtStatus'][0], 1)

    def test_web_restart_cancels_all_active_items_and_preserves_configuration(self):
        from reset_web_session import reset_web_session
        self.reserve(0)
        with api.SessionLocal.begin() as session:
            result = reset_web_session(session)
        self.assertEqual(result, {'gyms': 1, 'cancelled': 3})
        self.assertEqual(self.gym()['courtStatus'], [0] * 6)
        self.assertEqual(self.gym()['courtTickets'], {})
        self.assertEqual(self.gym()['name'], self.data['name'])
        self.assertEqual(self.gym()['courtObservation'], self.data['courtObservation'])
        self.assertTrue(all(item['status'] == 'cancelled' for item in self.queue().values()))
        with api.SessionLocal.begin() as session:
            self.assertEqual(reset_web_session(session)['cancelled'], 0)
        self.assertEqual(self.reserve(0).status_code, 200)

    def test_stale_analysis_allows_reservation_but_masks_unknown_count(self):
        self.set_gym(courtObservation={"0": {"status": "active", "personCount": 0,
                                            "occupancy": "empty", "lastSeen": time.time()-10}})
        self.assertEqual(self.reserve(0).status_code, 200)
        value = self.client.get('/api/gyms/gym').json()['data']['courtObservation']['0']
        self.assertEqual(value['status'], 'unknown')
        self.assertIsNone(value['personCount'])

    def test_confirmed_empty_preserves_called_reservation(self):
        self.assertEqual(self.reserve(0).status_code, 200)
        before = self.queue()
        response = self.client.patch('/api/gyms/gym', headers={'X-Internal-Key': 'demo-test-key'},
            json={'data': {'courtStatusByCourt': {'0': 0}, 'courtObservation': {'0': {
                'status': 'active', 'occupancy': 'empty', 'personCount': 0}}}})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.gym()['courtStatus'][0], 1)
        self.assertEqual(self.queue(), before)

    def test_atomic_occupied_recovery_does_not_dispatch_waiting_team(self):
        self.set_gym(courtObservation={'0': {'status': 'unknown'}})
        with api.SessionLocal.begin() as session:
            session.add(api.QueueItem(id='waiting', gym_id='gym', data={
                'status': 'waiting', 'courtIndex': 0, 'number': 3, 'ticketNumber': 'wait'}))
        response = self.client.patch('/api/gyms/gym', headers={'X-Internal-Key': 'demo-test-key'},
            json={'data': {'courtStatusByCourt': {'0': 2}, 'courtObservation': {'0': {
                'status': 'active', 'occupancy': 'playing', 'personCount': 4}}}})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.gym()['courtStatus'][0], 2)
        self.assertEqual(self.queue()['waiting']['status'], 'waiting')

    def test_court_one_reservation_and_hidden_records_preserved(self):
        before = self.queue()
        response = self.reserve(0)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["courtIndex"], 0)
        self.assertEqual(self.gym()["courtStatus"], [1, 1, 0, 0, 0, 0])
        self.assertEqual(self.gym()["courtTickets"]["1"], "existing-ticket")
        for key, value in before.items(): self.assertEqual(self.queue()[key], value)

    def test_hidden_reservations_rejected_without_writes(self):
        before = self.queue()
        for index in range(1, 6): self.assertEqual(self.reserve(index).status_code, 403)
        self.assertEqual(self.gym(), self.data)
        self.assertEqual(self.queue(), before)

    def test_fastest_only_allocates_court_one(self):
        self.assertEqual(self.reserve(-1).json()["courtIndex"], 0)

    def test_busy_court_one_queues_instead_of_using_other_free_courts(self):
        self.set_gym(courtStatus=[2, 1, 0, 0, 0, 0])
        response = self.reserve(-1)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["courtIndex"], -1)
        self.assertEqual(response.json()["queueItem"]["data"]["status"], "waiting")
        self.assertEqual(self.gym()["courtStatus"], [2, 1, 0, 0, 0, 0])

    def test_unknown_or_missing_observation_allows_reservation_and_queue(self):
        for observation in ({"0": {"status": "unknown"}}, {}):
            self.set_gym(courtObservation=observation)
            for index in (-1, 0): self.assertEqual(self.reserve(index).status_code, 200)
        called = [item for item in self.queue().values()
                  if item.get('courtIndex') == 0 and item.get('status') == 'called']
        self.assertEqual(len(called), 1)
        self.assertEqual(self.gym()['courtStatus'][0], 1)

    def test_unknown_busy_court_accepts_waiting_without_overwriting_ticket(self):
        self.set_gym(courtObservation={'0': {'status': 'unknown'}},
                     courtStatus=[2, 1, 0, 0, 0, 0],
                     courtTickets={'0': 'playing-ticket', '1': 'existing-ticket'})
        response = self.reserve(0)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['queueItem']['data']['status'], 'waiting')
        self.assertEqual(self.gym()['courtTickets']['0'], 'playing-ticket')
        self.assertEqual(self.gym()['courtStatus'][0], 2)

    def test_unknown_free_court_still_respects_prior_queue(self):
        self.set_gym(courtObservation={'0': {'status': 'unknown'}})
        with api.SessionLocal.begin() as session:
            session.add(api.QueueItem(id='prior', gym_id='gym', data={
                'status': 'waiting', 'courtIndex': 0, 'number': 3, 'ticketNumber': 'prior'}))
        selected = self.reserve(0)
        self.assertEqual(selected.status_code, 200)
        self.assertEqual(selected.json()['queueItem']['data']['status'], 'waiting')
        response = self.reserve(-1)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()['queueItem']['data']['status'], 'waiting')
        self.assertEqual(self.gym()['courtStatus'][0], 0)

    def test_zero_or_unknown_counts_do_not_block_dispatching_first_waiting_team(self):
        for observation in ({'status': 'unknown'}, {'status': 'active', 'personCount': 0,
                                                    'lastSeen': time.time()}):
            with self.subTest(observation=observation):
                self.set_gym(courtObservation={'0': observation}, courtStatus=[0, 1, 0, 0, 0, 0])
                response = self.reserve(0)
                self.assertEqual(response.status_code, 200)
                with api.SessionLocal.begin() as session:
                    gym = session.get(api.Gym, 'gym')
                    self.assertTrue(api._dispatch_next(session, gym, 0))
                self.assertEqual(self.gym()['courtStatus'][0], 1)

    def test_manual_assignment_endpoint_removed(self):
        before_gym = self.gym()
        before_queue = self.queue()
        response = self.client.post('/api/gyms/gym/manual-assign', headers=self.admin,
            json={'courtIndex': 0, 'ticketNumber': 'manual'})
        self.assertEqual(response.status_code, 404)
        self.assertEqual(self.gym(), before_gym)
        self.assertEqual(self.queue(), before_queue)

    def test_hidden_queue_create_update_move_and_delete_rejected(self):
        before = self.queue()
        for index in range(1, 6):
            r = self.client.post("/api/gyms/gym/queue", headers=self.admin,
                                 json={"data": {"courtIndex": index, "status": "waiting"}})
            self.assertEqual(r.status_code, 403)
        for item_id in before:
            for patch_data in ({"status": "cancelled"}, {"courtIndex": 0}):
                r = self.client.patch(f"/api/gyms/gym/queue/{item_id}", headers=self.admin,
                                      json={"data": patch_data})
                self.assertEqual(r.status_code, 403)
            self.assertEqual(self.client.delete(f"/api/gyms/gym/queue/{item_id}",
                                                headers=self.admin).status_code, 403)
        self.assertEqual(self.queue(), before)

    def test_court_one_queue_cannot_be_moved_to_hidden_court(self):
        item = self.reserve(0).json()["queueItem"]
        r = self.client.patch(f"/api/gyms/gym/queue/{item['id']}", headers=self.admin,
                              json={"data": {"courtIndex": 3}})
        self.assertEqual(r.status_code, 403)
        self.assertEqual(self.queue()[item['id']]["courtIndex"], 0)

    def test_direct_gym_patch_cannot_reset_hidden_data(self):
        changes = [
            {"courtCount": 1}, {"courtStatus": [0]}, {"courtStatus": [0] * 6},
            {"courtTickets": {}}, {"courtObservation": {"1": {"status": "active"}}},
            {"courtStatusByCourt": {"2": 0}}, {"demoMode": False},
            {"courtStatus": [0, True, 0, 0, 0, 0]},
        ]
        for data in changes:
            r = self.client.patch("/api/gyms/gym", headers={"X-Internal-Key": "demo-test-key"},
                                  json={"data": data})
            self.assertEqual(r.status_code, 403, data)
        self.assertEqual(self.gym(), self.data)

    def test_roi_update_preserves_other_court_polygons(self):
        old = {"version": 2, "courts": {"0": {"points": [1]}, "1": {"points": [2]}}}
        import json
        self.set_gym(courtROI=json.dumps(old))
        changed = copy.deepcopy(old)
        changed["courts"]["0"] = {"points": [3]}
        r = self.client.patch("/api/gyms/gym", headers=self.admin,
                              json={"data": {"courtROI": json.dumps(changed)}})
        self.assertEqual(r.status_code, 200)
        changed["courts"].pop("1")
        r = self.client.patch("/api/gyms/gym", headers=self.admin,
                              json={"data": {"courtROI": json.dumps(changed)}})
        self.assertEqual(r.status_code, 403)

    def test_people_json_passes_through_and_unknown_is_null(self):
        for observation in ({"status": "active", "reason": "", "personCount": 2},
                            {"status": "unknown", "reason": "camera_disconnected", "personCount": None}):
            r = self.client.patch("/api/gyms/gym", headers={"X-Internal-Key": "demo-test-key"},
                                  json={"data": {"courtObservation": {"0": observation}}})
            self.assertEqual(r.status_code, 200)
            returned = r.json()["data"]["courtObservation"]["0"]
            self.assertIsInstance(returned.pop("lastSeen"), (float, int))
            for key, value in observation.items(): self.assertEqual(returned[key], value)
            stored = self.gym()["courtObservation"]["0"]
            self.assertIn("lastSeen", stored)
            for key, value in observation.items(): self.assertEqual(stored[key], value)
        self.assertEqual(self.gym()["courtObservation"]["1"], self.data["courtObservation"]["1"])

    def expire_once(self):
        async def run():
            with patch.object(api.asyncio, "sleep", AsyncMock(side_effect=[None, asyncio.CancelledError()])):
                try: await api._expire_calls_worker()
                except asyncio.CancelledError: pass
        asyncio.run(run())

    def test_hidden_expiry_pauses_and_resumes_when_mode_off(self):
        before = self.queue()
        self.expire_once()
        self.assertEqual(self.queue(), before)
        self.assertEqual(self.gym(), self.data)
        api.DEMO_MODE = False
        self.expire_once()
        self.assertEqual(self.queue()["hidden-called"]["status"], "skipped")

    def test_court_one_expiry_still_runs(self):
        item = self.reserve(0).json()["queueItem"]
        with api.SessionLocal.begin() as session:
            row = session.get(api.QueueItem, item["id"])
            row.data = {**row.data, "calledAt": (datetime.now(timezone.utc) - timedelta(hours=1)).isoformat()}
        self.expire_once()
        self.assertEqual(self.queue()[item["id"]]["status"], "skipped")
        self.assertEqual(self.gym()["courtStatus"][0], 0)
        self.assertEqual(self.queue()["hidden-called"], self.hidden[0])

    def test_hidden_dispatch_and_playing_transition_do_not_mutate(self):
        before = self.queue()
        with api.SessionLocal.begin() as session:
            gym = session.get(api.Gym, "gym")
            for index in range(1, 6):
                self.assertFalse(api._dispatch_next(session, gym, index))
                self.assertFalse(api._mark_called_playing(session, "gym", index))
        self.assertEqual(self.queue(), before)
        self.assertEqual(self.gym(), self.data)

    def test_mode_off_restores_six_courts_and_reservations(self):
        api.DEMO_MODE = False
        data = self.client.get("/api/gyms/gym").json()["data"]
        self.assertFalse(data["demoMode"])
        self.assertEqual(data["courtCount"], 6)
        self.assertEqual(len(data["courtStatus"]), 6)
        with api.SessionLocal.begin() as session:
            self.assertTrue(api._dispatch_next(session, session.get(api.Gym, "gym"), 5))
        for index in range(1, 6): self.assertEqual(self.reserve(index).status_code, 200)

    def test_metadata_is_response_only_and_gym_deletion_is_blocked(self):
        self.assertTrue(self.client.get("/api/gyms/gym").json()["data"]["demoMode"])
        self.assertNotIn("demoMode", self.gym())
        self.assertEqual(self.client.delete("/api/gyms/gym", headers=self.admin).status_code, 403)
        self.assertEqual(self.gym(), self.data)

    def test_demo_startup_never_creates_schema_or_seed(self):
        async def run():
            with patch.object(api.Base.metadata, "create_all") as create:
                async with api.lifespan(api.app):
                    with api.SessionLocal() as session:
                        self.assertIsNone(session.get(api.Gym, "CYzgOAjqJcaKUqq8Z9Uq"))
                create.assert_not_called()
        asyncio.run(run())


if __name__ == "__main__":
    unittest.main(verbosity=2)
