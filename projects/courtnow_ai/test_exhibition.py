"""Exhibition geometry/state contracts without camera, model downloads or production DB."""
import types
import unittest
import asyncio
import time

import cv2
import numpy as np

from test_ai_regression import ENV, ROI, State, Tensor, extract


class ExhibitionTests(unittest.TestCase):
    def setUp(self):
        self.roi = np.array([[35, 30], [65, 30], [92, 90], [8, 90]], np.float32)

    def count(self, x, y, reliable=True):
        return ENV['count_in_court']([{'cx': x, 'cy': y, 'footReliable': reliable}], self.roi)

    def test_body_inside_feet_outside(self):
        self.assertEqual(self.count(50, 95), 0)

    def test_upper_narrow_region(self):
        self.assertEqual(self.count(50, 31), 1)
        self.assertEqual(self.count(20, 31), 0)
        self.assertEqual(self.count(20, 80), 1)

    def test_edges_and_vertices_are_inside(self):
        for point in [(35, 30), (65, 30), (92, 90), (8, 90), (50, 30), (21.5, 60)]:
            with self.subTest(point=point): self.assertEqual(self.count(*point), 1)

    def test_hidden_feet_never_count_as_inside(self):
        self.assertEqual(self.count(50, 60, False), 0)
        self.assertEqual(ENV['count_in_court']([{'cx': 50, 'cy': 60}], self.roi), 0)

    def test_total_five_inside_three(self):
        people = [{'cx': x, 'cy': 60, 'footReliable': True} for x in [30, 40, 50, 0, 99]]
        self.assertEqual(len(people), 5)
        self.assertEqual(ENV['count_in_court'](people, self.roi), 3)

    def test_uncertain_person_outside_court_does_not_hide_inside_count(self):
        people = [{'cx': 50, 'cy': 60, 'footReliable': True}] * 3
        people.append({'x1': 75, 'y1': 0, 'x2': 95, 'y2': 20, 'footReliable': False})
        self.assertEqual(ENV['count_in_court'](people, self.roi), 3)
        self.assertFalse(ENV['court_count_uncertain'](people, self.roi))

    def test_uncertain_person_overlapping_court_still_blocks_empty_confirmation(self):
        person = {'x1': 40, 'y1': 20, 'x2': 60, 'y2': 60, 'footReliable': False}
        self.assertTrue(ENV['court_count_uncertain']([person], self.roi))

    def test_normalized_portrait_resolution(self):
        for width, height in [(481, 641), (721, 1281), (1081, 1921)]:
            roi = ROI['analysis_roi'](None, 0, width, height)
            np.testing.assert_allclose(roi / [width-1, height-1],
                                       [[.35,.30],[.65,.30],[.92,.90],[.08,.90]], atol=1e-6)

    def test_fixed_does_not_overwrite_saved_roi(self):
        raw = ROI['updated_roi'](None, 0, [[1,1],[80,1],[80,80],[1,80]], 101,101)
        fixed = ROI['analysis_roi'](raw, 0,101,101)
        saved = ROI['analysis_roi'](raw, 0,101,101,'saved')
        self.assertFalse(np.array_equal(fixed, saved))
        self.assertIsNone(ROI['analysis_roi'](None,0,101,101,'saved'))

    def test_three_to_four_and_four_to_three(self):
        state = State()
        self.assertEqual([state.observe(3,t) for t in range(3)], [None,None,None])
        self.assertIsNone(state.occupancy)
        self.assertEqual([state.observe(4,t) for t in range(3,6)], [None,None,'playing'])
        self.assertEqual([state.observe(3,t) for t in range(6,9)], [None,None,None])
        self.assertEqual(state.occupancy,'playing')

    def test_same_category_fluctuations_confirm(self):
        state = State()
        self.assertEqual([state.observe(n,t) for t,n in enumerate([1,3,2])], [None,None,None])

    def test_only_four_or_more_can_start_from_empty(self):
        state = State()
        for t in range(31): state.observe(0,t)
        for t,n in enumerate([1,2,3,1,2,3],31):
            self.assertIsNone(state.observe(n,t))
            self.assertEqual(state.occupancy,'empty')
        for t,n in enumerate([4,4,3,4,5],37):
            self.assertIsNone(state.observe(n,t))
            self.assertEqual(state.occupancy,'empty')
        self.assertEqual(state.observe(4,42),'playing')

    def test_category_noise_does_not_switch(self):
        state = State()
        for t in range(3): state.observe(4,t)
        for t,n in enumerate([3,4,3,4,3],3): self.assertIsNone(state.observe(n,t))
        self.assertEqual(state.occupancy,'playing')

    def test_30_continuous_seconds_required(self):
        state = State()
        for t in range(30):
            self.assertIsNone(state.observe(0,t))
            self.assertEqual(state.observation,'unknown')
        self.assertEqual(state.observe(0,30),'empty')

    def test_camera_gap_breaks_empty_timer(self):
        state = State()
        for t in range(29): state.observe(0,t)
        self.assertIsNone(state.observe(0,40))
        for t in range(41,70): self.assertIsNone(state.observe(0,t))
        self.assertEqual(state.observe(0,70),'empty')

    def test_recovery_requires_three_new_samples(self):
        for reason in ['camera_disconnected','analysis_error','roi_missing','feet_uncertain']:
            state = State()
            for t in range(3): state.observe(4,t)
            state.unknown(reason)
            self.assertIsNone(state.occupancy)
            self.assertEqual([state.observe(4,t) for t in range(3,6)], [None,None,'playing'])

    def test_pose_visibility_validates_bbox_bottom_without_replacing_it(self):
        class KeyArray:
            def __init__(self, value): self.value = np.asarray(value)
            def __getitem__(self, index): return Tensor(self.value[index])
        class Box:
            xyxy = [Tensor([30.5, 10, 69.5, 80])]
            conf = [.9]
        xy = np.zeros((1,17,2)); xy[0,15:17] = [[40,75],[60,75]]
        confidence = np.ones((1,17))
        result = types.SimpleNamespace(boxes=[Box()], keypoints=types.SimpleNamespace(
            xy=KeyArray(xy), conf=KeyArray(confidence)))
        model = lambda *a, **kw: [result]
        person = ENV['detect_persons'](model,np.zeros((100,100,3),np.uint8))[0]
        self.assertTrue(person['footReliable'])
        self.assertEqual((person['cx'],person['cy']),(50.,80.))
        confidence[0,15] = .1
        result.keypoints.conf = KeyArray(confidence)
        self.assertFalse(ENV['detect_persons'](model,np.zeros((100,100,3),np.uint8))[0]['footReliable'])


class LatestCameraTests(unittest.IsolatedAsyncioTestCase):
    async def test_latest_frame_replaces_old_frames(self):
        camera_class = extract('detect.py', {'LatestCamera'}, {
            'asyncio': asyncio, 'time': time, 'FRAME_TIMEOUT_SECONDS': 3})['LatestCamera']
        source = asyncio.Queue()
        camera = camera_class(types.SimpleNamespace(recv=source.get))
        reader = asyncio.create_task(camera.read())
        try:
            for value in [b'old', b'older', b'newest']: source.put_nowait(value)
            await asyncio.sleep(0)
            self.assertEqual(camera.queue.qsize(), 1)
            self.assertEqual(await camera.recv(), b'newest')
        finally:
            reader.cancel()
            with self.assertRaises(asyncio.CancelledError): await reader

    async def test_stale_frame_is_discarded_and_disconnect_is_propagated(self):
        camera_class = extract('detect.py', {'LatestCamera'}, {
            'asyncio': asyncio, 'time': time, 'FRAME_TIMEOUT_SECONDS': 3})['LatestCamera']
        camera = camera_class(None)
        camera.queue.put_nowait((b'stale', time.monotonic()-10))
        receiver = asyncio.create_task(camera.recv())
        await asyncio.sleep(0)
        self.assertFalse(receiver.done())
        camera.queue.put_nowait((RuntimeError('disconnected'), time.monotonic()))
        with self.assertRaisesRegex(RuntimeError, 'disconnected'): await receiver


if __name__ == '__main__':
    unittest.main()
