"""Thirty-second visibility grace, with monotonic fake time and no production DB."""
import unittest
from test_ai_regression import State
import test_full_integration as integration


class OcclusionTests(unittest.TestCase):
    def occupied(self, count=4):
        state = State()
        for t in range(3): state.observe(count, t)
        return state

    def test_hold_playing_until_exact_30_seconds(self):
        state=self.occupied()
        for t in range(3,33):
            state.uncertain(t)
            self.assertEqual(state.occupancy,'playing')
            self.assertFalse(state.counts_valid)
            self.assertIsNone(state._zero_since)
        state.uncertain(33)
        self.assertEqual(state.observation,'unknown')
        self.assertIsNone(state.occupancy)

    def test_hold_occupied_without_inventing_count(self):
        state=self.occupied(4)
        state.uncertain(3)
        self.assertEqual(state.occupancy,'playing')
        self.assertEqual(state.reason,'feet_occluded')
        self.assertFalse(state.counts_valid)

    def test_startup_and_empty_cannot_gain_occupied_grace(self):
        for known_empty in [False,True]:
            state=State()
            if known_empty:
                for t in range(31): state.observe(0,t)
            state.uncertain(31)
            self.assertEqual(state.observation,'unknown')
            self.assertIsNone(state.occupancy)

    def test_three_valid_samples_recover_and_may_change_category(self):
        state=self.occupied()
        state.uncertain(3)
        for t,count in [(4,1),(5,3)]:
            self.assertIsNone(state.observe(count,t))
            self.assertEqual(state.occupancy,'playing')
            self.assertFalse(state.counts_valid)
        self.assertIsNone(state.observe(2,6))
        self.assertEqual(state.occupancy,'playing')
        self.assertTrue(state.counts_valid)
        self.assertIsNone(state._uncertain_since)

    def test_zero_timer_starts_after_three_clear_recovery_samples(self):
        state=self.occupied()
        for t in range(3,20): state.observe(0,t)
        state.uncertain(20)
        self.assertIsNone(state._zero_since)
        for t in [21,22]:
            self.assertIsNone(state.observe(0,t))
            self.assertIsNone(state._zero_since)
        self.assertIsNone(state.observe(0,23))
        self.assertEqual(state._zero_since,23)
        for t in range(24,53): self.assertIsNone(state.observe(0,t))
        self.assertEqual(state.observe(0,53),'empty')

    def test_partial_recovery_never_extends_the_grace_deadline(self):
        state=self.occupied()
        for t in range(3,33):
            if t%3==0: state.uncertain(t)
            else: state.observe(4,t)
        state.observe(4,33)
        self.assertEqual(state.observation,'unknown')
        self.assertIsNone(state.occupancy)

    def test_clear_recovery_uses_consecutive_categories(self):
        state=self.occupied()
        state.uncertain(3)
        for t,count in enumerate([3,4,3,4],4):
            state.observe(count,t)
            self.assertFalse(state.counts_valid)
        state.observe(4,8)
        state.observe(4,9)
        self.assertTrue(state.counts_valid)
        self.assertEqual(state.occupancy,'playing')

    def test_errors_and_frame_gaps_bypass_grace(self):
        for reason in ['camera_disconnected','analysis_error','frame_timeout','roi_missing']:
            state=self.occupied()
            state.uncertain(3)
            state.unknown(reason)
            self.assertIsNone(state.occupancy)
            self.assertIsNone(state._uncertain_since)
        state=self.occupied()
        state.uncertain(10)
        self.assertEqual(state.observation,'unknown')


class OcclusionAPITests(unittest.TestCase):
    def test_grace_payload_keeps_state_hides_count_and_preserves_reservations(self):
        fixture=integration.FullIntegrationTests()
        fixture.setUp()
        try:
            state=State()
            for _ in range(3): fixture.sample(state,4)
            before_hidden=fixture.fixture.queue()
            for t in range(3,33):
                state.uncertain(t)
                fixture.publish(fixture.client,state,1,4,None)
                gym=fixture.fixture.client.get('/api/gyms/gym').json()['data']
                observation=gym['courtObservation']['0']
                self.assertEqual(gym['courtStatus'][0],2)
                self.assertEqual(observation['status'],'active')
                self.assertEqual(observation['occupancy'],'playing')
                self.assertIsNone(observation['personCount'])
                self.assertIsNone(observation['insidePersonCount'])
                self.assertEqual(observation['totalPersonCount'],4)
            state.uncertain(33)
            fixture.publish(fixture.client,state,0,4,None)
            gym=fixture.fixture.client.get('/api/gyms/gym').json()['data']
            self.assertEqual(gym['courtObservation']['0']['status'],'unknown')
            self.assertEqual(fixture.fixture.reserve(0).status_code,409)
            self.assertEqual(fixture.fixture.queue(),before_hidden)
        finally:
            fixture.tearDown()


if __name__=='__main__': unittest.main()
