import ast
import asyncio
import json
import os
import pathlib
import time
import types
import unittest
from dataclasses import dataclass
from unittest.mock import AsyncMock, Mock

import cv2
import httpx
import numpy as np
from websockets.exceptions import ConnectionClosedOK

ROOT = pathlib.Path(__file__).resolve().parent


def extract(file, names, namespace):
    tree = ast.parse((ROOT / file).read_text(encoding='utf-8-sig'))
    nodes = [n for n in tree.body
             if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef))
             and n.name in names]
    assert len(nodes) == len(names)
    exec(compile(ast.Module(body=nodes, type_ignores=[]), str(ROOT / file), 'exec'), namespace)
    return namespace


ROI = extract('roi_setup.py', {'_roi_document', 'normalized_points', 'roi_for_frame',
                              'updated_roi', 'LiveROIEditor', 'ROIEditorControls', 'analysis_roi', 'fixed_roi_for_frame'},
              {'np': np, 'cv2': cv2, 'json': json, 'FIXED_ROI_POINTS': ((.35,.30),(.65,.30),(.92,.90),(.08,.90))})
State = extract('court_observation.py', {'CourtObservation'},
                {'dataclass': dataclass, '__name__': '__main__'})['CourtObservation']
ENV = extract('detect.py', {'detect_persons', 'count_in_court', 'court_count_uncertain', 'draw_debug', 'handle_client', 'open_preview_window',
                          'update_analysis', 'send_tcp_status', '_gym_data', 'update_observation', 'update_database', 'save_roi'}, {
    'os': os, 'np': np, 'cv2': cv2, 'asyncio': asyncio, 'json': json, 'time': time, 'httpx': httpx,
    'CourtObservation': State, 'LiveROIEditor': ROI['LiveROIEditor'],
    'ConnectionClosed': ConnectionClosedOK, 'ENTRY_CONFIRM_SAMPLES': 3,
    'PERSON_EXIT_SECONDS': 3., 'EMPTY_CONFIRM_SECONDS': 30., 'RECOVERY_CONFIRM_SAMPLES': 3,
    'FRAME_TIMEOUT_SECONDS': 3., 'ANALYZE_INTERVAL': 1., 'SHOW_PREVIEW': False,
    'GYM_NAME': 'test', 'GYM_ID': 'test-gym', 'TARGET_COURT': 0,
    '_camera_connected': False, 'INFERENCE_DEVICE': 'cpu', 'CONFIDENCE_THRESHOLD': .2,
    'TCP_RELAY_ENABLED': False, '_tcp_writer': None, '_tcp_retry_at': 0.,
    'TCP_SERVER_HOST': '127.0.0.1', 'TCP_SERVER_PORT': 9000,
    'TCP_CONNECT_TIMEOUT_SECONDS': .1, 'TCP_SEND_TIMEOUT_SECONDS': .1, 'TCP_RETRY_SECONDS': 5.,
    'ROIEditorControls': ROI['ROIEditorControls'], 'roi_for_frame': ROI['roi_for_frame'],
    'updated_roi': ROI['updated_roi'], 'COURT_ROI_RAW': None,
    'analysis_roi': ROI['analysis_roi'], 'ROI_MODE': 'saved',
})
POLYGON = np.array([[10, 10], [90, 10], [70, 90], [30, 90]], np.int32)


def rebound(name, namespace):
    fn = ENV[name]
    return types.FunctionType(fn.__code__, namespace, argdefs=fn.__defaults__)


class Tensor:
    def __init__(self, value): self.value = np.array(value)
    def cpu(self): return self
    def numpy(self): return self.value


class Box:
    xyxy = [Tensor([35, 0, 45, 50])]
    conf = [.9]


class Original17(unittest.TestCase):
    def test_foot_bottom_not_center(self):
        model = lambda *a, **kw: [types.SimpleNamespace(boxes=[Box()])]
        p = ENV['detect_persons'](model, np.zeros((100, 100, 3), np.uint8))[0]
        self.assertEqual((p['cx'], p['cy']), (40, 50))

    def test_inside(self):
        self.assertEqual(ENV['count_in_court']([{'footReliable': True, 'cx': 50, 'cy': 50}], POLYGON), 1)

    def test_outside(self):
        self.assertEqual(ENV['count_in_court']([{'footReliable': True, 'cx': 5, 'cy': 50}], POLYGON), 0)

    def test_edge(self):
        self.assertEqual(ENV['count_in_court']([{'footReliable': True, 'cx': 20, 'cy': 50}], POLYGON), 1)

    def test_vertex(self):
        self.assertEqual(ENV['count_in_court']([{'footReliable': True, 'cx': 10, 'cy': 10}], POLYGON), 1)

    def test_mixed(self):
        self.assertEqual(ENV['count_in_court']([{'footReliable': True, 'cx': 50, 'cy': 50}, {'footReliable': True, 'cx': 5, 'cy': 50}], POLYGON), 1)

    def test_missing_roi(self):
        with self.assertRaises(ValueError): ENV['count_in_court']([], None)

    def test_roi_roundtrip(self):
        raw = ROI['updated_roi'](None, 0, POLYGON.tolist(), 101, 101)
        np.testing.assert_array_equal(ROI['roi_for_frame'](raw, 0, 101, 101), POLYGON)
        np.testing.assert_array_equal(ROI['roi_for_frame'](raw, 0, 201, 201), POLYGON * 2)

    def test_old_pixel_roi(self):
        np.testing.assert_array_equal(ROI['roi_for_frame']([POLYGON.tolist()], 0, 101, 101), POLYGON)

    def test_editor_four_points(self):
        e = ROI['LiveROIEditor']()
        e.start(np.zeros((100, 100, 3), np.uint8))
        for point in [(10, 10), (90, 10), (70, 90), (30, 90), (50, 50)]:
            e.on_mouse(cv2.EVENT_LBUTTONDOWN, *point, None, None)
        self.assertEqual(len(e.points), 4)
        self.assertEqual(e.draw().shape, (100, 100, 3))

    def test_debug_colors(self):
        people = [dict(footReliable=True, cx=50, cy=70, x1=45, y1=60, x2=55, y2=70),
                  dict(footReliable=True, cx=5, cy=70, x1=1, y1=60, x2=9, y2=70)]
        out = ENV['draw_debug'](np.zeros((100, 100, 3), np.uint8), people, POLYGON, State(), 1, 1)
        self.assertEqual(tuple(out[70, 50]), (0, 255, 0))
        self.assertEqual(tuple(out[70, 5]), (0, 165, 255))

    def test_three_equal_samples(self):
        s = State()
        self.assertEqual([s.observe(4, t) for t in range(3)], [None, None, 'playing'])

    def test_changing_counts_do_not_confirm(self):
        s = State()
        self.assertEqual([s.observe(n, t) for t, n in enumerate([1, 2, 1])], [None, None, None])
        self.assertIsNone(s.occupancy)
        self.assertTrue(s.counts_valid)

    def test_empty_30_seconds(self):
        s = State()
        for t in range(3): s.observe(1, t)
        self.assertIsNone(s.observe(0, 3))
        for t in range(4, 33): self.assertIsNone(s.observe(0, t))
        self.assertIsNone(s.observe(0, 32.9))
        self.assertEqual(s.observe(0, 33), 'empty')

    def test_return_resets_empty(self):
        s = State()
        s.observe(0, 0)
        s.observe(1, 29)
        self.assertIsNone(s.observe(0, 30))
        for t in range(31, 60): self.assertIsNone(s.observe(0, t))
        self.assertEqual(s.observe(0, 60), 'empty')

    def test_unknown_resets(self):
        s = State()
        for t in range(3): s.observe(1, t)
        s.unknown('camera_disconnected')
        self.assertEqual(s.observation, 'unknown')
        self.assertEqual(s.confirmed_count, 0)
        self.assertIsNone(s._occupancy)

    def test_handler_faults_and_recovery(self):
        clock, events, responses, next_error = [100.], [], [], [False]
        fake_time = types.SimpleNamespace(monotonic=lambda: clock[0], perf_counter=lambda: clock[0])
        encoded = cv2.imencode('.jpg', np.zeros((100, 100, 3), np.uint8))[1].tobytes()
        actions = ['good'] * 5 + ['timeout'] + ['good'] * 3 + ['invalid'] + ['good'] * 3 + ['aierror'] + ['good'] * 3

        class Socket:
            async def recv(self):
                if not actions: raise ConnectionClosedOK(None, None)
                action = actions.pop(0)
                clock[0] += 4 if action == 'timeout' else 1.1
                if action == 'timeout': raise asyncio.TimeoutError
                next_error[0] = action == 'aierror'
                return b'invalid' if action == 'invalid' else encoded

            async def send(self, message): responses.append(json.loads(message))

        def detect(*args):
            if next_error[0]: raise RuntimeError('simulated inference failure')
            return [{'footReliable': True, 'cx': 50, 'cy': 50}] * 4

        async def relay(*args): pass
        g = dict(ENV)
        g.update(time=fake_time, analysis_roi=lambda *a: POLYGON, COURT_ROI_RAW=None,
                 detect_persons=detect, update_observation=lambda db, s, r='', **kw: events.append((s, r)),
                 update_database=lambda db, t: events.append(('transition', t)), send_tcp_status=relay,
                 update_analysis=lambda db, obs, count, total, transition: events.append(('transition', transition)) if transition else None)
        asyncio.run(rebound('handle_client', g)(Socket(), None, None))
        self.assertEqual([r['observation'] for r in responses[:5]], ['unknown', 'unknown', 'active', 'active', 'active'])
        self.assertIn(('transition', 'playing'), events)
        for reason in ['frame_timeout', 'invalid_frame', 'analysis_error', 'camera_disconnected']:
            self.assertIn(('unknown', reason), events)
        for start in [5, 8, 12]:
            self.assertEqual([r['observation'] for r in responses[start:start + 3]], ['unknown', 'unknown', 'active'])
        self.assertFalse(g['_camera_connected'])


def relay_env():
    g = dict(ENV)
    g.update(TCP_RELAY_ENABLED=True, _tcp_writer=None, _tcp_retry_at=0.)
    g['_gym_data'] = Mock(return_value={'courtStatus': [0, 2]})
    g['asyncio'] = types.SimpleNamespace(open_connection=AsyncMock(), wait_for=asyncio.wait_for, to_thread=asyncio.to_thread,
                                       TimeoutError=asyncio.TimeoutError)
    return g, rebound('send_tcp_status', g)


class RelayTests(unittest.IsolatedAsyncioTestCase):
    async def test_disabled_no_network_no_db_1000_calls(self):
        g, f = relay_env()
        g['TCP_RELAY_ENABLED'] = False
        t = time.perf_counter()
        for _ in range(1000): await f(None, State(), 0)
        print('DISABLED_1000_CALLS_MS', round((time.perf_counter() - t) * 1000, 3))
        g['asyncio'].open_connection.assert_not_called()
        g['_gym_data'].assert_not_called()

    async def test_connect_timeout_and_cancel(self):
        g, f = relay_env()
        cancelled = []

        async def slow(*args):
            try: await asyncio.sleep(10)
            finally: cancelled.append(True)

        g['asyncio'].open_connection = AsyncMock(side_effect=slow)
        t = time.perf_counter()
        await f(None, State(), 0)
        elapsed = time.perf_counter() - t
        self.assertTrue(cancelled)
        self.assertLess(elapsed, .5)
        self.assertGreater(elapsed, .08)
        self.assertIsNone(g['_tcp_writer'])
        self.assertGreater(g['_tcp_retry_at'], time.monotonic() + 4.8)
        print('CONNECT_TIMEOUT_MS', round(elapsed * 1000, 2))

    async def test_refusal_cooldown_and_retry_after_five_seconds(self):
        g, f = relay_env()
        clock = [10.]
        g['time'] = types.SimpleNamespace(monotonic=lambda: clock[0])
        g['asyncio'].open_connection = AsyncMock(side_effect=ConnectionRefusedError)
        await f(None, State(), 0)
        self.assertEqual(g['_tcp_retry_at'], 15.)
        clock[0] = 14.999
        await f(None, State(), 0)
        self.assertEqual(g['asyncio'].open_connection.await_count, 1)
        clock[0] = 15.
        await f(None, State(), 0)
        self.assertEqual(g['asyncio'].open_connection.await_count, 2)
        g['_gym_data'].assert_not_called()

    async def test_send_timeout_closes_writer_and_cooldown(self):
        g, f = relay_env()
        writer = Mock()

        async def slow(): await asyncio.sleep(10)
        writer.drain = AsyncMock(side_effect=slow)
        g['_tcp_writer'] = writer
        t = time.perf_counter()
        await f(None, State(), 0)
        elapsed = time.perf_counter() - t
        self.assertLess(elapsed, .5)
        writer.close.assert_called_once()
        self.assertIsNone(g['_tcp_writer'])
        await f(None, State(), 0)
        g['asyncio'].open_connection.assert_not_called()
        self.assertEqual(g['_gym_data'].call_count, 1)
        print('SEND_TIMEOUT_MS', round(elapsed * 1000, 2))

    async def test_success_preserves_framed_payload_and_reuses_connection(self):
        g, f = relay_env()
        writer = Mock()
        writer.drain = AsyncMock()
        g['asyncio'].open_connection.return_value = (None, writer)
        s = State()
        for t in range(3): s.observe(1, t)
        await f(None, s, 1)
        await f(None, s, 1)
        g['asyncio'].open_connection.assert_awaited_once_with('127.0.0.1', 9000)
        packet = writer.write.call_args.args[0]
        self.assertEqual(int.from_bytes(packet[:4], 'big'), len(packet) - 4)
        data = json.loads(packet[4:])
        self.assertEqual(data['court_states'], [0, 2])
        self.assertEqual(data['person_counts'], [1, None])
        self.assertEqual(data['court_index'], 0)
        writer.close.assert_not_called()

    async def test_write_failure_is_optional(self):
        g, f = relay_env()
        writer = Mock()
        writer.write.side_effect = BrokenPipeError
        g['_tcp_writer'] = writer
        await f(None, State(), 0)
        writer.close.assert_called_once()
        self.assertIsNone(g['_tcp_writer'])

    async def test_disabled_still_publishes_api_state(self):
        calls = []
        data = {'courtStatus': [0], 'courtObservation': {}}

        def respond(request):
            calls.append((request.method, request.url.path,
                          json.loads(request.content) if request.content else None))
            return httpx.Response(200, json={'data': data})

        with httpx.Client(base_url='http://mock.test', transport=httpx.MockTransport(respond)) as client:
            g = dict(ENV)
            g['TCP_RELAY_ENABLED'] = False
            for name in ['_gym_data', 'update_observation', 'update_database', 'send_tcp_status']:
                g[name] = rebound(name, g)
            g['update_observation'](client, 'active')
            g['update_database'](client, 'occupied')
            await g['send_tcp_status'](client, State(), 1)
        patches = [body['data'] for method, path, body in calls if method == 'PATCH']
        self.assertIn({'courtObservation': {'0': {'status': 'active', 'reason': '', 'personCount': None, 'insidePersonCount': None, 'totalPersonCount': None, 'occupancy': None}}}, patches)
        self.assertIn({'courtStatusByCourt': {'0': 2}}, patches)
        self.assertTrue(all(path == '/api/gyms/test-gym' for _, path, _ in calls))

    def test_execution_option_parsing(self):
        tree = ast.parse((ROOT / 'detect.py').read_text(encoding='utf-8-sig'))
        node = next(n for n in tree.body if isinstance(n, ast.Assign)
                    and any(isinstance(t, ast.Name) and t.id == 'TCP_RELAY_ENABLED' for t in n.targets))
        for value, expected in [('0', False), ('false', False), ('off', False),
                                ('1', True), ('true', True), (None, True)]:
            g = {'os': types.SimpleNamespace(getenv=lambda key, default, v=value: default if v is None else v)}
            exec(compile(ast.Module(body=[node], type_ignores=[]), 'option', 'exec'), g)
            self.assertEqual(g['TCP_RELAY_ENABLED'], expected)


class ObservationCountTests(unittest.TestCase):
    def test_active_count_reaches_existing_api_path(self):
        calls = []
        def respond(request):
            if request.method == 'PATCH': calls.append(json.loads(request.content)['data'])
            return httpx.Response(200, json={'data': {'courtObservation': {}}})
        with httpx.Client(base_url='http://mock.test', transport=httpx.MockTransport(respond)) as client:
            ENV['update_observation'](client, 'active', person_count=2)
        self.assertEqual(calls, [{'courtObservation': {'0': {
            'status': 'active', 'reason': '', 'personCount': 2, 'insidePersonCount': 2, 'totalPersonCount': None, 'occupancy': None}}}])

    def test_unknown_never_publishes_stale_or_zero_count(self):
        calls = []
        def respond(request):
            if request.method == 'PATCH': calls.append(json.loads(request.content)['data'])
            return httpx.Response(200, json={'data': {'courtObservation': {}}})
        with httpx.Client(base_url='http://mock.test', transport=httpx.MockTransport(respond)) as client:
            ENV['update_observation'](client, 'unknown', 'camera_disconnected', person_count=2)
        self.assertIsNone(calls[0]['courtObservation']['0']['personCount'])


class DemoAIStartupTests(unittest.IsolatedAsyncioTestCase):
    async def run_startup(self, demo):
        class StopBeforeNetwork(Exception): pass
        class Server:
            async def __aenter__(self): raise StopBeforeNetwork()
            async def __aexit__(self, *args): pass
        g = dict(ENV)
        g.update(init_database_api=lambda: object(),
                 select_gym=lambda db: ('test-gym', {'demoMode': demo, 'courtCount': 6}),
                 select_court=Mock(return_value=5), update_observation=Mock(),
                 YOLO=Mock(), TCP_RELAY_ENABLED=True, INTERNAL_API_KEY='test-key', PORT=8765,
                 torch=types.SimpleNamespace(cuda=types.SimpleNamespace(is_available=lambda: True)),
                 socket=types.SimpleNamespace(gethostname=lambda: 'test', gethostbyname=lambda host: '127.0.0.1'),
                 websockets=types.SimpleNamespace(serve=lambda *args, **kwargs: Server()),
                 handle_client_wrapper=lambda db, model: None)
        extract('detect.py', {'main'}, g)
        with self.assertRaises(StopBeforeNetwork): await g['main']()
        return g

    async def test_demo_forces_first_court_and_tcp_off_keeps_cuda_selection(self):
        g = await self.run_startup(True)
        self.assertEqual(g['TARGET_COURT'], 0)
        self.assertFalse(g['TCP_RELAY_ENABLED'])
        self.assertEqual(g['INFERENCE_DEVICE'], 0)
        g['select_court'].assert_not_called()

    async def test_normal_mode_keeps_existing_court_selection(self):
        g = await self.run_startup(False)
        self.assertEqual(g['TARGET_COURT'], 5)
        self.assertTrue(g['TCP_RELAY_ENABLED'])
        g['select_court'].assert_called_once_with(6)


class ToolbarTests(unittest.TestCase):
    def make(self):
        editor = ROI['LiveROIEditor']()
        controls = ROI['ROIEditorControls'](editor)
        controls.draw(np.zeros((360, 640, 3), np.uint8))
        return editor, controls

    def test_toolbar_above_image(self):
        editor, controls = self.make()
        image = np.full((360, 640, 3), 123, np.uint8)
        out = controls.draw(image)
        self.assertEqual(out.shape, (452, 640, 3))
        np.testing.assert_array_equal(out[92:], image)

    def test_edit_button_is_not_a_polygon_point(self):
        editor, controls = self.make()
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 80, 20, None, None)
        self.assertEqual(controls.consume_action(), 'edit')
        self.assertIsNone(controls.consume_action())
        self.assertEqual(editor.points, [])

    def test_save_requires_four_points(self):
        editor, controls = self.make()
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 240, 20, None, None)
        self.assertIsNone(controls.consume_action())
        editor.start(np.zeros((360, 640, 3), np.uint8))
        for x, y in [(100, 100), (500, 100), (500, 300)]:
            controls.on_mouse(cv2.EVENT_LBUTTONDOWN, x, y + 92, None, None)
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 240, 20, None, None)
        self.assertIsNone(controls.consume_action())
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 100, 392, None, None)
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 240, 20, None, None)
        self.assertEqual(controls.consume_action(), 'save')

    def test_click_coordinates_exclude_toolbar(self):
        editor, controls = self.make()
        editor.start(np.zeros((360, 640, 3), np.uint8))
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 123, 326, None, None)
        self.assertEqual(editor.points, [(123, 234)])

    def test_outside_clicks_ignored(self):
        editor, controls = self.make()
        editor.start(np.zeros((360, 640, 3), np.uint8))
        for point in [(10, 0), (10, 70), (-1, 100), (640, 100), (10, 452)]:
            controls.on_mouse(cv2.EVENT_LBUTTONDOWN, *point, None, None)
        self.assertEqual(editor.points, [])

    def test_redraw_action_available_during_edit(self):
        editor, controls = self.make()
        editor.start(np.zeros((360, 640, 3), np.uint8))
        editor.points = [(10, 10)] * 4
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 80, 20, None, None)
        self.assertEqual(controls.consume_action(), 'edit')
        editor.start(np.zeros((360, 640, 3), np.uint8))
        self.assertEqual(editor.points, [])

    def test_undo_and_cancel_actions(self):
        editor, controls = self.make()
        editor.start(np.zeros((360, 640, 3), np.uint8))
        editor.points = [(10, 10)]
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 400, 20, None, None)
        self.assertEqual(controls.consume_action(), 'undo')
        controls.on_mouse(cv2.EVENT_LBUTTONDOWN, 560, 20, None, None)
        self.assertEqual(controls.consume_action(), 'cancel')

    def test_saved_coordinates_use_original_frame_dimensions(self):
        editor, controls = self.make()
        editor.start(np.zeros((360, 640, 3), np.uint8))
        points = [(100, 100), (500, 100), (500, 300), (100, 300)]
        for x, y in points: controls.on_mouse(cv2.EVENT_LBUTTONDOWN, x, y + 92, None, None)
        raw = ROI['updated_roi'](None, 0, editor.points, 640, 360)
        np.testing.assert_array_equal(ROI['roi_for_frame'](raw, 0, 640, 360), np.array(points))

    def test_mouse_save_processed_while_no_new_frames_arrive(self):
        patches, observations, clock = [], [], [100.]
        jpg = cv2.imencode('.jpg', np.zeros((360, 640, 3), np.uint8))[1].tobytes()
        actions = [(80, 20), (100, 192), (500, 192), (500, 392), (100, 392), (240, 20)]
        class UI:
            def __getattr__(self, name): return getattr(cv2, name)
            def namedWindow(self, *args): pass
            def setMouseCallback(self, window, callback): self.callback = callback
            def imshow(self, *args): pass
            def destroyWindow(self, *args): pass
            def waitKey(self, *args):
                x, y = actions.pop(0)
                self.callback(cv2.EVENT_LBUTTONDOWN, x, y, None, None)
                return -1
        class Socket:
            calls = 0
            async def recv(self):
                self.calls += 1
                clock[0] += .05
                if self.calls == 1: return jpg
                if self.calls <= 6: raise asyncio.TimeoutError
                raise ConnectionClosedOK(None, None)
            async def send(self, message): pass
        class Response:
            def raise_for_status(self): pass
        class DB:
            def patch(self, path, json): patches.append((path, json)); return Response()
        ui = UI()
        g = dict(ENV)
        g.update(SHOW_PREVIEW=True, cv2=ui,
                 open_preview_window=lambda window: None,
                 time=types.SimpleNamespace(monotonic=lambda: clock[0], perf_counter=lambda: clock[0]),
                 _gym_data=lambda db: {'courtStatus': [0], 'courtROI': None},
                 update_observation=lambda db, state, reason='', **kw: observations.append((state, reason)))
        async def relay(*args): pass
        g['send_tcp_status'] = relay
        g['save_roi'] = rebound('save_roi', g)
        asyncio.run(rebound('handle_client', g)(Socket(), DB(), None))
        self.assertEqual(len(patches), 1)
        self.assertEqual(patches[0][0], '/api/gyms/test-gym')
        raw = patches[0][1]['data']['courtROI']
        np.testing.assert_array_equal(ROI['roi_for_frame'](raw, 0, 640, 360),
                                      np.array([[100, 100], [500, 100], [500, 300], [100, 300]]))
        self.assertEqual(actions, [])
        self.assertFalse(ui.callback.__self__.editor.active)
        self.assertIn(('unknown', 'roi_calibration'), observations)


if __name__ == '__main__':
    unittest.main(verbosity=2)
