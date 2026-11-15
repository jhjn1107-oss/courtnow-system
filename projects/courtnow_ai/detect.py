"""One-phone, one-court YOLO receiver and live ROI calibration."""

import asyncio
import json
import os
import socket
import time
from pathlib import Path

import cv2
import httpx
import numpy as np
import torch
import websockets
from websockets.exceptions import ConnectionClosed
from dotenv import load_dotenv
from ultralytics import YOLO

from court_observation import CourtObservation
from roi_setup import LiveROIEditor, ROIEditorControls, analysis_roi, updated_roi

load_dotenv()

PORT = 8765
ANALYZE_INTERVAL = 1.0
FRAME_TIMEOUT_SECONDS = 3.0
ENTRY_CONFIRM_SAMPLES = 3
RECOVERY_CONFIRM_SAMPLES = 3
PERSON_EXIT_SECONDS = 3.0
EMPTY_CONFIRM_SECONDS = 30.0
CONFIDENCE_THRESHOLD = 0.2
SHOW_PREVIEW = os.getenv("COURTNOW_SHOW_PREVIEW", "1") == "1"
ROI_MODE = os.getenv("COURTNOW_ROI_MODE", "fixed")
TCP_SERVER_HOST = "127.0.0.1"
TCP_SERVER_PORT = 9000
TCP_RELAY_ENABLED = os.getenv("COURTNOW_TCP_RELAY_ENABLED", "1").strip().lower() in {
    "1", "true", "yes", "on",
}
TCP_CONNECT_TIMEOUT_SECONDS = 0.1
TCP_SEND_TIMEOUT_SECONDS = 0.1
TCP_RETRY_SECONDS = 5.0
API_URL = os.getenv("COURTNOW_API_URL", "http://127.0.0.1:8000")
INTERNAL_API_KEY = os.getenv("INTERNAL_API_KEY", "")

GYM_ID = None
GYM_NAME = ""
COURT_COUNT = 0
TARGET_COURT = None
COURT_ROI_RAW = None
INFERENCE_DEVICE = "cpu"
_tcp_writer = None
_tcp_retry_at = 0.0
_camera_connected = False


def init_database_api():
    client = httpx.Client(
        base_url=API_URL,
        headers={"X-Internal-Key": INTERNAL_API_KEY},
        timeout=5.0,
    )
    client.get("/health").raise_for_status()
    return client


def select_gym(db):
    response = db.get("/api/gyms")
    response.raise_for_status()
    gyms = response.json()
    if not gyms:
        raise RuntimeError("No gym is registered")
    configured = os.getenv("COURTNOW_GYM_ID", "").strip()
    if configured:
        for gym in gyms:
            if gym["id"] == configured:
                return gym["id"], gym["data"]
        raise ValueError("COURTNOW_GYM_ID must name an existing gym")
    for number, gym in enumerate(gyms, 1):
        data = gym["data"]
        print(f"[{number}] {data.get('name', 'Unknown')} ({data.get('courtCount', 0)} courts)")
    while True:
        try:
            chosen = int(input("Gym number: ")) - 1
            if 0 <= chosen < len(gyms):
                return gyms[chosen]["id"], gyms[chosen]["data"]
        except ValueError:
            pass
        print("Choose a listed gym number.")


def select_court(count):
    configured = os.getenv("COURTNOW_CAMERA_COURT", "")
    while True:
        try:
            value = int(configured or input(f"Camera court number (1-{count}): "))
            if 1 <= value <= count:
                return value - 1
        except ValueError:
            pass
        if configured:
            raise ValueError("COURTNOW_CAMERA_COURT must name an existing court")
        print("Choose an existing court number.")


def detect_persons(model, frame):
    global INFERENCE_DEVICE
    try:
        results = model(frame, classes=[0], conf=CONFIDENCE_THRESHOLD,
                        device=INFERENCE_DEVICE, verbose=False)
    except (RuntimeError, AssertionError) as error:
        if INFERENCE_DEVICE != 0:
            raise
        print(f"[GPU] Inference failed ({type(error).__name__}); switching to CPU")
        INFERENCE_DEVICE = "cpu"
        model.to("cpu")
        results = model(frame, classes=[0], conf=CONFIDENCE_THRESHOLD,
                        device="cpu", verbose=False)
    persons = []
    keypoints = getattr(results[0], "keypoints", None)
    for index, box in enumerate(results[0].boxes):
        x1, y1, x2, y2 = map(float, box.xyxy[0].cpu().numpy())
        reliable = False
        if keypoints is not None and keypoints.conf is not None:
            ankles = keypoints.xy[index, 15:17].cpu().numpy()
            confidence = keypoints.conf[index, 15:17].cpu().numpy()
            # Pose validates visibility only. Polygon membership ALWAYS uses bbox bottom center.
            reliable = bool((confidence >= 0.5).all()
                            and np.isfinite(ankles).all()
                            and (ankles[:, 0] >= x1).all() and (ankles[:, 0] <= x2).all()
                            and (ankles[:, 1] >= y1 + .55 * (y2-y1)).all()
                            and (ankles[:, 1] <= y2).all()
                            and y2 < frame.shape[0] - 2
                            and x1 > 1 and x2 < frame.shape[1] - 2)
        persons.append({
            "cx": (x1 + x2) / 2, "cy": y2, "footReliable": reliable,
            "x1": x1, "y1": y1, "x2": x2, "y2": y2,
            "conf": float(box.conf[0]),
        })
    return persons


def count_in_court(persons, roi):
    if roi is None:
        raise ValueError("Court ROI is required for automatic counting")
    return sum(cv2.pointPolygonTest(roi, (float(p["cx"]), float(p["cy"])), False) >= 0
               for p in persons if p.get("footReliable", False))


def court_count_uncertain(persons, roi):
    """Only ambiguous detections overlapping this court can invalidate its count."""
    polygon = np.asarray(roi, dtype=np.float32)
    for person in persons:
        if person.get("footReliable", False):
            continue
        x1, y1 = person.get("x1"), person.get("y1")
        x2, y2 = person.get("x2"), person.get("y2")
        if None in (x1, y1, x2, y2):
            return True
        box = np.array([[x1, y1], [x2, y1], [x2, y2], [x1, y2]], dtype=np.float32)
        overlap, _ = cv2.intersectConvexConvex(polygon, box)
        if overlap > 0:
            return True
    return False


def _gym_data(db):
    response = db.get(f"/api/gyms/{GYM_ID}")
    response.raise_for_status()
    return response.json()["data"]


def update_observation(db, state, reason="", person_count=None, total_count=None, occupancy=None):
    """Publish camera validity without changing the existing court status."""
    data = _gym_data(db)
    observations = dict(data.get("courtObservation") or {})
    value = {"status": state, "reason": reason,
             "personCount": person_count if state == "active" else None,
             "insidePersonCount": person_count if state == "active" else None,
             "totalPersonCount": total_count,
             "occupancy": occupancy if state == "active" else None}
    if observations.get(str(TARGET_COURT)) == value:
        return False
    db.patch(f"/api/gyms/{GYM_ID}", json={"data": {
        "courtObservation": {str(TARGET_COURT): value},
    }}).raise_for_status()
    return True


def update_database(db, transition):
    """Apply one confirmed transition to the selected court only."""
    data = _gym_data(db)
    statuses = list(data.get("courtStatus", []))
    if TARGET_COURT >= len(statuses):
        raise RuntimeError("Selected court is absent from courtStatus")
    old = statuses[TARGET_COURT]
    new = 2 if transition in ("occupied", "playing") else 0
    if old == new or (transition == "empty" and old != 2):
        return False
    db.patch(f"/api/gyms/{GYM_ID}", json={"data": {
        "courtStatusByCourt": {str(TARGET_COURT): new},
    }}).raise_for_status()
    print(f"[Court {TARGET_COURT + 1}] status {old} -> {new}")
    return True


def update_analysis(db, observation, count, total, transition):
    value = {"status": observation.observation, "reason": observation.reason,
             "personCount": int(count) if observation.counts_valid else None,
             "insidePersonCount": int(count) if observation.counts_valid else None,
             "totalPersonCount": total, "occupancy": observation.occupancy}
    patch = {"courtObservation": {str(TARGET_COURT): value}}
    if transition:
        patch["courtStatusByCourt"] = {str(TARGET_COURT): 0 if transition == "empty" else 2}
        print(f"[Transition] court={TARGET_COURT + 1} -> {transition}")
    db.patch(f"/api/gyms/{GYM_ID}", json={"data": patch}).raise_for_status()


def save_roi(db, editor):
    global COURT_ROI_RAW, ROI_MODE
    height, width = editor.frame.shape[:2]
    data = _gym_data(db)
    raw = updated_roi(data.get("courtROI"), TARGET_COURT,
                      editor.points, width, height)
    db.patch(f"/api/gyms/{GYM_ID}", json={"data": {
        "courtROI": raw,
    }}).raise_for_status()
    COURT_ROI_RAW = raw
    ROI_MODE = "saved"
    editor.cancel()
    print(f"[ROI] Saved normalized ROI for court {TARGET_COURT + 1}")


def draw_debug(frame, persons, roi, observation, count, frame_number):
    overlay = frame.copy()
    if roi is not None:
        cv2.polylines(overlay, [np.rint(roi).astype(np.int32)], True, (0, 255, 0), 2)
    for p in persons:
        inside = p.get("footReliable", False) and roi is not None and cv2.pointPolygonTest(
            roi, (float(p["cx"]), float(p["cy"])), False) >= 0
        color = (0, 255, 0) if inside else (0, 165, 255)
        cv2.rectangle(overlay, (int(p["x1"]), int(p["y1"])), (int(p["x2"]), int(p["y2"])), color, 2)
        cv2.circle(overlay, (round(p["cx"]), round(p["cy"])), 5, color, -1)
    cv2.putText(overlay,
                f"Court {TARGET_COURT + 1} | Total: {len(persons)} | ROI people: {count if observation.counts_valid and count is not None else '?'} "
                f"| confirmed: {observation.confirmed_count} | {observation.observation} "
                f"{observation.reason} | frame {frame_number}",
                (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (255, 255, 255), 2)
    cv2.putText(overlay, "Use the toolbar above to edit the floor ROI",
                (10, 55), cv2.FONT_HERSHEY_SIMPLEX, 0.55, (255, 255, 255), 2)
    return overlay


async def send_tcp_status(db, observation, count):
    global _tcp_writer, _tcp_retry_at
    if not TCP_RELAY_ENABLED or time.monotonic() < _tcp_retry_at:
        return
    try:
        if _tcp_writer is None:
            _, _tcp_writer = await asyncio.wait_for(
                asyncio.open_connection(TCP_SERVER_HOST, TCP_SERVER_PORT),
                timeout=TCP_CONNECT_TIMEOUT_SECONDS,
            )
        states = list((await asyncio.to_thread(_gym_data, db)).get("courtStatus", []))
        counts = [None] * len(states)
        if observation.observation == "active":
            counts[TARGET_COURT] = count
        payload = json.dumps({
            "gym_id": GYM_ID, "gym_name": GYM_NAME,
            "court_states": states, "person_counts": counts,
            "court_index": TARGET_COURT, "person_count": count,
            "observation": observation.observation,
            "reason": observation.reason,
        }).encode("utf-8")
        _tcp_writer.write(len(payload).to_bytes(4, "big") + payload)
        await asyncio.wait_for(_tcp_writer.drain(), timeout=TCP_SEND_TIMEOUT_SECONDS)
    except (OSError, asyncio.TimeoutError, httpx.HTTPError, RuntimeError):
        failed_writer, _tcp_writer = _tcp_writer, None
        _tcp_retry_at = time.monotonic() + TCP_RETRY_SECONDS
        if failed_writer is not None:
            try:
                failed_writer.close()
            except OSError:
                pass


def open_preview_window(window):
    """Show the GUI explicitly even when the supervisor was launched hidden."""
    cv2.namedWindow(window, cv2.WINDOW_NORMAL)
    cv2.resizeWindow(window, 520, 780)
    cv2.moveWindow(window, 40, 40)
    waiting = np.zeros((720, 480, 3), np.uint8)
    cv2.putText(waiting, "Camera connected - waiting for video", (12, 350),
                cv2.FONT_HERSHEY_SIMPLEX, .55, (255, 255, 255), 1)
    cv2.imshow(window, waiting)
    if os.name == 'nt':
        import ctypes
        from ctypes import wintypes
        user32 = ctypes.WinDLL('user32', use_last_error=True)
        user32.FindWindowW.argtypes = [wintypes.LPCWSTR, wintypes.LPCWSTR]
        user32.FindWindowW.restype = wintypes.HWND
        user32.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]
        user32.SetForegroundWindow.argtypes = [wintypes.HWND]
        user32.IsWindowVisible.argtypes = [wintypes.HWND]
        handle = user32.FindWindowW(None, window)
        if handle:
            user32.ShowWindow(handle, 9)  # SW_RESTORE overrides inherited SW_HIDE.
            user32.SetForegroundWindow(handle)
            print(f"[Preview] window={window!r} visible={bool(user32.IsWindowVisible(handle))}")
        else:
            print(f"[Preview] Window handle not found: {window!r}")
    else:
        print(f"[Preview] window={window!r} opened")


async def handle_client(websocket, db, model):
    global _camera_connected
    if _camera_connected:
        await websocket.close(code=1013, reason="One camera is already connected")
        return
    _camera_connected = True
    observation = CourtObservation(ENTRY_CONFIRM_SAMPLES, PERSON_EXIT_SECONDS,
                                   EMPTY_CONFIRM_SECONDS)
    editor = LiveROIEditor()
    controls = ROIEditorControls(editor) if SHOW_PREVIEW else None
    window = f"CourtNow AI - {GYM_NAME} - Court {TARGET_COURT + 1}"
    last_received = time.monotonic()
    last_analyze = 0.0
    frame_number = 0
    persons = []
    count = None
    roi = None
    frame = None
    recovery_streak = 0
    async def mark_unknown(reason):
        nonlocal recovery_streak
        recovery_streak = 0
        observation.unknown(reason)
        try:
            await asyncio.to_thread(update_observation, db, "unknown", reason)
        except Exception as error:
            print(f"[DB] Observation update failed: {type(error).__name__}")
        await send_tcp_status(db, observation, None)

    async def process_preview():
        nonlocal roi
        if not SHOW_PREVIEW or frame is None:
            return
        preview = editor.draw() if editor.active else draw_debug(
            frame, persons, roi, observation, count, frame_number)
        cv2.imshow(window, controls.draw(preview))
        key = cv2.waitKey(1) & 0xFF
        action = controls.consume_action() or {
            ord("r"): "edit", ord("z"): "undo", ord("c"): "cancel", ord("s"): "save",
        }.get(key)
        if action == "edit":
            editor.start(frame)
            controls.message = ""
            await mark_unknown("roi_calibration")
        elif action == "undo" and editor.active and editor.points:
            editor.points.pop()
            controls.message = ""
        elif action == "cancel" and editor.active:
            editor.cancel()
            controls.message = "Changes cancelled; the saved ROI is unchanged"
            await mark_unknown("waiting_for_valid_analysis")
        elif action == "save" and editor.active and len(editor.points) == 4:
            try:
                save_roi(db, editor)
                height, width = frame.shape[:2]
                roi = analysis_roi(COURT_ROI_RAW, TARGET_COURT, width, height, ROI_MODE)
                controls.message = "ROI SAVED | Live analysis will resume"
                await mark_unknown("waiting_for_valid_analysis")
            except Exception as error:
                controls.message = "Save failed. Check the four corners and API, then retry."
                print(f"[ROI] Save failed: {type(error).__name__}: {error}")

    try:
        if SHOW_PREVIEW:
            open_preview_window(window)
            cv2.setMouseCallback(window, controls.on_mouse)
        await mark_unknown("waiting_for_valid_analysis")
        while True:
            try:
                message = await asyncio.wait_for(
                    websocket.recv(), timeout=0.05 if SHOW_PREVIEW else 1.0)
            except asyncio.TimeoutError:
                if time.monotonic() - last_received >= FRAME_TIMEOUT_SECONDS:
                    if observation.reason != "frame_timeout":
                        await mark_unknown("frame_timeout")
                await process_preview()
                continue
            received_at = time.perf_counter()
            last_received = time.monotonic()
            if not isinstance(message, bytes):
                continue
            frame = cv2.imdecode(np.frombuffer(message, np.uint8), cv2.IMREAD_COLOR)
            decoded_at = time.perf_counter()
            if frame is None:
                await mark_unknown("invalid_frame")
                continue
            frame_number += 1
            height, width = frame.shape[:2]
            roi = analysis_roi(COURT_ROI_RAW, TARGET_COURT, width, height, ROI_MODE)

            if time.monotonic() - last_analyze >= ANALYZE_INTERVAL:
                last_analyze = time.monotonic()
                if editor.active:
                    await mark_unknown("roi_calibration")
                elif roi is None:
                    if observation.reason != "roi_missing":
                        await mark_unknown("roi_missing")
                    persons, count = [], None
                else:
                    try:
                        persons = await asyncio.to_thread(detect_persons, model, frame)
                        inferred_at = time.perf_counter()
                        if (time.monotonic() - last_received >= FRAME_TIMEOUT_SECONDS
                                or getattr(websocket, "disconnected", False)):
                            raise RuntimeError("Inference exceeded camera freshness window")
                        count = count_in_court(persons, roi)
                        print("[ROI] " + json.dumps([
                            {"foot": [p["cx"], p["cy"]],
                             "reliable": p.get("footReliable", False),
                             "inside": bool(p.get("footReliable", False) and cv2.pointPolygonTest(
                                 roi, (float(p["cx"]), float(p["cy"])), False) >= 0)}
                            for p in persons]))
                        if court_count_uncertain(persons, roi):
                            observation.uncertain(time.monotonic())
                            await asyncio.to_thread(update_analysis, db, observation, count, len(persons), None)
                        else:
                            transition = observation.observe(int(count), time.monotonic())
                            # One atomic PATCH publishes validity and occupancy before dispatching queues.
                            await asyncio.to_thread(update_analysis, db, observation, count, len(persons), transition)
                            if transition:
                                await send_tcp_status(db, observation, count)
                        finished_at = time.perf_counter()
                        print(f"[Timing] frame={frame_number} device={INFERENCE_DEVICE} "
                              f"decode={(decoded_at-received_at)*1000:.1f}ms "
                              f"infer={(inferred_at-decoded_at)*1000:.1f}ms "
                              f"roi_db={(finished_at-inferred_at)*1000:.1f}ms "
                              f"total={len(persons)} inside={count} confirmed={observation.confirmed_count} "
                              f"state={observation.occupancy} reason={observation.reason}")
                    except Exception as error:
                        print(f"[AI] Analysis failed: {type(error).__name__}: {error}")
                        await mark_unknown("analysis_error")

            await process_preview()
            try:
                await websocket.send(json.dumps({
                    "court_index": TARGET_COURT,
                    "person_count": count if observation.counts_valid else None,
                    "total_person_count": len(persons),
                    "roi_points": (roi / np.array([width - 1, height - 1])).tolist() if roi is not None else None,
                    "occupancy": observation.occupancy,
                    "observation": observation.observation,
                    "reason": observation.reason, "frame": frame_number,
                }))
            except ConnectionClosed:
                break
    except ConnectionClosed:
        pass
    finally:
        await mark_unknown("camera_disconnected")
        if SHOW_PREVIEW:
            try:
                cv2.destroyWindow(window)
            except cv2.error:
                pass
        _camera_connected = False


async def main():
    global GYM_ID, GYM_NAME, COURT_COUNT, TARGET_COURT, COURT_ROI_RAW, INFERENCE_DEVICE
    global TCP_RELAY_ENABLED
    db = init_database_api()
    GYM_ID, gym = select_gym(db)
    GYM_NAME = gym.get("name", "Unknown")
    COURT_COUNT = int(gym.get("courtCount", 0))
    if gym.get("demoMode"):
        TCP_RELAY_ENABLED = False
    TARGET_COURT = 0 if gym.get("demoMode") else select_court(COURT_COUNT)
    COURT_ROI_RAW = gym.get("courtROI")
    if not INTERNAL_API_KEY:
        raise RuntimeError("INTERNAL_API_KEY is required to save ROI and observation status")
    update_observation(db, "unknown", "waiting_for_camera")
    model = YOLO(os.getenv("COURTNOW_YOLO_MODEL", "yolov8n-pose.pt"))
    INFERENCE_DEVICE = 0 if torch.cuda.is_available() else "cpu"
    print(f"[YOLO] device={'GPU 0' if INFERENCE_DEVICE == 0 else 'CPU'}")
    print(f"[TCP] relay={'ON' if TCP_RELAY_ENABLED else 'OFF'}")
    print(f"[Camera] Selected court {TARGET_COURT + 1}; listening on 0.0.0.0:{PORT}. "
          "Run Check-Exhibition.ps1 for the current hotspot Wi-Fi IPv4.")
    print(f"[ROI] mode={ROI_MODE}; fixed trapezoid by default; toolbar retains manual calibration")
    async with websockets.serve(handle_client_wrapper(db, model), "0.0.0.0", PORT, max_queue=1):
        await asyncio.to_thread(detect_persons, model, np.zeros((640, 480, 3), np.uint8))
        ready_file = os.getenv("COURTNOW_AI_READY_FILE")
        if ready_file:
            Path(ready_file).write_text(json.dumps({
                "pid": os.getpid(), "modelLoaded": True,
                "device": str(model.predictor.device), "port": PORT,
                "roiMode": ROI_MODE, "waitingForCamera": True,
                "occlusionGraceSeconds": CourtObservation().occlusion_seconds,
            }), encoding="utf-8")
        print(f"[Ready] model={model.predictor.device} camera_port={PORT}")
        await asyncio.Future()


def handle_client_wrapper(db, model):
    async def handler(websocket):
        camera = LatestCamera(websocket)
        reader = asyncio.create_task(camera.read())
        try:
            await handle_client(camera, db, model)
        finally:
            reader.cancel()
            try:
                await reader
            except asyncio.CancelledError:
                pass
    return handler


class LatestCamera:
    """Drain incoming video while inference/API work runs; retain only newest JPEG."""

    def __init__(self, websocket):
        self.websocket = websocket
        self.queue = asyncio.Queue(maxsize=1)
        self.disconnected = False

    async def read(self):
        try:
            while True:
                message = await self.websocket.recv()
                if not isinstance(message, bytes):
                    continue
                if self.queue.full():
                    self.queue.get_nowait()
                self.queue.put_nowait((message, time.monotonic()))
        except Exception as error:
            self.disconnected = True
            if self.queue.full():
                self.queue.get_nowait()
            self.queue.put_nowait((error, time.monotonic()))

    async def recv(self):
        while True:
            message, received = await self.queue.get()
            if isinstance(message, Exception):
                raise message
            if time.monotonic() - received < FRAME_TIMEOUT_SECONDS:
                return message

    async def send(self, message):
        await self.websocket.send(message)

    async def close(self, **kwargs):
        await self.websocket.close(**kwargs)


if __name__ == "__main__":
    asyncio.run(main())
