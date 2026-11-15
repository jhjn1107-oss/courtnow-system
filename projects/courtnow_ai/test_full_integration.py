"""Detector state -> real FastAPI routes -> isolated in-memory SQLite JSON.

No production PostgreSQL, real reservations or network camera are used.
"""
import copy
import json
import os
from pathlib import Path
import unittest

import test_demo_mode as fixtures
from test_ai_regression import ENV, State, rebound


class FullIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.fixture = fixtures.DemoModeTests('test_court_one_reservation_and_hidden_records_preserved')
        self.fixture.setUp()
        self.payloads = {}
        self.clock = 0
        test = self
        class APIAdapter:
            def patch(self, path, json):
                return test.fixture.client.patch(path, json=json,
                    headers={'X-Internal-Key':'demo-test-key'})
        self.client = APIAdapter()
        namespace = dict(ENV, GYM_ID='gym', TARGET_COURT=0)
        self.publish = rebound('update_analysis', namespace)

    def tearDown(self):
        self.fixture.tearDown()

    def sample(self, state, count, total=None):
        transition = state.observe(count, self.clock)
        self.clock += 1
        self.publish(self.client, state, count, count if total is None else total, transition)
        response = self.fixture.client.get('/api/gyms/gym')
        self.assertEqual(response.status_code, 200)
        return response.json()['data']

    def test_every_count_and_fault_recovery_reaches_api(self):
        for count in range(5):
            state = State()
            for i in range(31 if count == 0 else 3):
                gym = self.sample(state, count, count+2)
                if i < (30 if count == 0 else 2):
                    self.assertEqual(gym['courtObservation']['0']['status'],'unknown')
            observation = gym['courtObservation']['0']
            self.assertEqual(observation['status'],'active')
            self.assertEqual(observation['personCount'],count)
            self.assertEqual(observation['totalPersonCount'],count+2)
            self.assertEqual(observation['occupancy'], 'empty' if count==0 else (None if count<4 else 'playing'))
            self.payloads[str(count)] = copy.deepcopy(gym)
        state.unknown('camera_disconnected')
        self.publish(self.client,state,0,0,None)
        gym=self.fixture.client.get('/api/gyms/gym').json()['data']
        self.assertIsNone(gym['courtObservation']['0']['personCount'])
        self.assertEqual(self.fixture.reserve(0).status_code,409)
        self.payloads['unknown']=copy.deepcopy(gym)
        for i in range(3):
            gym=self.sample(state,4)
            self.assertEqual(gym['courtObservation']['0']['status'],'active' if i==2 else 'unknown')
        self.payloads['recovered']=copy.deepcopy(gym)
        self.assertEqual(self.fixture.gym()['courtStatus'][1:],self.fixture.data['courtStatus'][1:])
        for item in self.fixture.hidden:
            self.assertEqual(self.fixture.queue()[item['id']],item)
        output=os.getenv('COURTNOW_TEST_PAYLOAD_OUTPUT')
        if output:
            Path(output).write_text(json.dumps(self.payloads,ensure_ascii=True,indent=2),encoding='utf-8')

    def test_reservation_and_queue_survive_ai_transitions(self):
        state=State()
        for _ in range(31): self.sample(state,0)
        reservation=self.fixture.reserve(0)
        self.assertEqual(reservation.status_code,200)
        first_id=reservation.json()['queueItem']['id']
        waiting=self.fixture.reserve(0)
        self.assertEqual(waiting.status_code,200)
        waiting_id=waiting.json()['queueItem']['id']
        for _ in range(3): self.sample(state,1)
        self.assertEqual(self.fixture.queue()[first_id]['status'],'called')
        self.assertEqual(self.fixture.queue()[waiting_id]['status'],'waiting')
        for _ in range(3): self.sample(state,4)
        self.assertEqual(self.fixture.queue()[first_id]['status'],'playing')
        self.assertEqual(self.fixture.gym()['courtStatus'][0],2)
        for _ in range(31): self.sample(state,0)
        self.assertEqual(self.fixture.queue()[waiting_id]['status'],'called')
        self.assertEqual(self.fixture.gym()['courtStatus'][0],1)
        self.assertEqual(self.fixture.gym()['courtStatus'][1:],self.fixture.data['courtStatus'][1:])


if __name__ == '__main__':
    unittest.main()
