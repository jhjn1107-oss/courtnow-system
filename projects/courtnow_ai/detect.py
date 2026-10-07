"""
CourtNow AI Server - detect.py (WebSocket + ROI 방식)

사용법:
  python detect.py
  → 터미널에 출력된 IP를 카메라 앱에 입력

필요 패키지:
  pip install ultralytics firebase-admin opencv-python websockets
"""

import asyncio
import json
import time
import socket
import errno
import numpy as np
import cv2
import websockets
import os
import httpx
from dotenv import load_dotenv
from ultralytics import YOLO

load_dotenv()

# ============================================================
# ★ 설정 ★
# ============================================================
PORT                 = 8765
ANALYZE_INTERVAL     = 1.0       # 분석 주기 (초)
DATABASE_INTERVAL    = 1.0       # PostgreSQL API 업데이트 주기 (초)
EMPTY_CONFIRM_COUNT  = 10        # N번 연속 비어야 '비어있음' 처리
CONFIDENCE_THRESHOLD = 0.2       # YOLO 신뢰도 (낮을수록 잘 잡힘)
SHOW_PREVIEW         = True      # 디버그 창 표시 (PC에서 확인용)
# ============================================================

# ============================================================
# ★ TCP 설정 (tcp_udp_server.py와 통신) ★
# ============================================================
TCP_SERVER_HOST = "127.0.0.1"
TCP_SERVER_PORT = 9000
# ============================================================

GYM_ID     = None
GYM_NAME   = ""
COURT_COUNT = 0
COURT_ROIS  = []   # numpy 배열 목록

_tcp_writer = None

# 상태
court_states   = []
empty_counters = []
person_counts  = []
last_analyze   = 0
last_firebase  = 0
frame_count    = 0

API_URL = os.getenv("COURTNOW_API_URL", "http://127.0.0.1:8000")
INTERNAL_API_KEY = os.getenv("INTERNAL_API_KEY", "")


# ── TCP 연결 / 전송 ─────────────────────────────────────────
async def connect_tcp():
    global _tcp_writer
    try:
        _, writer = await asyncio.open_connection(TCP_SERVER_HOST, TCP_SERVER_PORT)
        _tcp_writer = writer
        print(f"[TCP] 중계 서버 연결 성공: {TCP_SERVER_HOST}:{TCP_SERVER_PORT}")
    except ConnectionRefusedError:
        print(f"[오류 {errno.ECONNREFUSED}] 중계 서버에 연결할 수 없습니다. tcp_udp_server.py를 먼저 실행하세요.")
        _tcp_writer = None
    except TimeoutError:
        print(f"[오류 {errno.ETIMEDOUT}] 중계 서버 연결 시간 초과 — 서버 상태를 확인하세요.")
        _tcp_writer = None
    except OSError as e:
        print(f"[오류 {e.errno}] TCP 연결 실패: {e.strerror}")
        _tcp_writer = None


async def send_tcp_status():
    global _tcp_writer
    if _tcp_writer is None:
        try:
            await connect_tcp()
        except Exception:
            return
    if _tcp_writer is None:
        return
    try:
        payload = json.dumps({
            "gym_id":        GYM_ID,
            "gym_name":      GYM_NAME,
            "court_states":  list(court_states),
            "person_counts": list(person_counts),
        }).encode('utf-8')
        header = len(payload).to_bytes(4, 'big')
        _tcp_writer.write(header + payload)
        await _tcp_writer.drain()
    except BrokenPipeError:
        print(f"[오류 {errno.EPIPE}] 전송 중 연결 끊김 — 다음 업데이트 시 재연결 시도")
        _tcp_writer = None
    except ConnectionResetError:
        print(f"[오류 {errno.ECONNRESET}] 중계 서버가 연결을 강제 종료했습니다. 재연결 시도")
        _tcp_writer = None
    except OSError as e:
        print(f"[오류 {e.errno}] TCP 전송 실패: {e.strerror}")
        try:
            _tcp_writer.close()
        except Exception:
            pass
        _tcp_writer = None


# ── PostgreSQL API 초기화 ───────────────────────────────────
def init_database_api():
    client = httpx.Client(
        base_url=API_URL,
        headers={"X-Internal-Key": INTERNAL_API_KEY},
        timeout=5.0,
    )
    response = client.get("/health")
    response.raise_for_status()
    return client


# ── 체육관 선택 ─────────────────────────────────────────────
def select_gym(db):
    print("\n[체육관 목록]")
    response = db.get("/api/gyms")
    response.raise_for_status()
    gyms = response.json()

    if not gyms:
        print("  등록된 체육관이 없습니다!")
        return None, None

    for i, gym in enumerate(gyms):
        data    = gym["data"]
        name    = data.get("name", "Unknown")
        cc      = data.get("courtCount", 0)
        has_roi = bool(data.get("courtROI", ""))
        status  = "ROI ✓" if has_roi else "ROI ✗"
        print(f"  [{i + 1}] {name} (코트 {cc}개, {status})")

    while True:
        try:
            idx = int(input("\n체육관 번호 선택: ")) - 1
            if 0 <= idx < len(gyms):
                gym  = gyms[idx]
                data = gym["data"]
                print(f"\n[✓] '{data.get('name')}' 선택됨")
                return gym["id"], data
        except ValueError:
            pass
        print("  잘못된 입력입니다.")


# ── ROI 로드 ────────────────────────────────────────────────
def load_court_rois(gym_data):
    raw = gym_data.get("courtROI", "")
    if not raw:
        return []
    if isinstance(raw, str):
        try:
            roi_list = json.loads(raw)
        except json.JSONDecodeError:
            print("[⚠] ROI 파싱 실패 - ROI 없이 전체 화면으로 감지합니다")
            return []
    else:
        roi_list = raw

    result = []
    for court in roi_list:
        if court and len(court) >= 3:
            result.append(np.array(court, dtype=np.int32))
        else:
            result.append(None)
    return result


# ── 배열 크기 맞추기 ────────────────────────────────────────
def ensure_arrays(n):
    while len(court_states) < n:
        court_states.append(0)
        empty_counters.append(0)
        person_counts.append(0)
    while len(court_states) > n:
        court_states.pop()
        empty_counters.pop()
        person_counts.pop()


# ── 사람 감지 ────────────────────────────────────────────────
def detect_persons(model, frame):
    results = model(frame, classes=[0], conf=CONFIDENCE_THRESHOLD, verbose=False)
    persons = []
    for box in results[0].boxes:
        x1, y1, x2, y2 = map(int, box.xyxy[0].cpu().numpy())
        persons.append({
            'cx': (x1 + x2) // 2,
            'cy': y2,           # 발 위치 기준
            'x1': x1, 'y1': y1, 'x2': x2, 'y2': y2,
            'conf': float(box.conf[0]),
        })
    return persons


# ── 코트 안 사람 수 ─────────────────────────────────────────
def count_in_court(persons, roi):
    if roi is None:
        return len(persons)  # ROI 없으면 전체 화면 기준
    count = 0
    for p in persons:
        if cv2.pointPolygonTest(roi, (float(p['cx']), float(p['cy'])), False) >= 0:
            count += 1
    return count


# ── PostgreSQL 업데이트 ──────────────────────────────────────
def update_database(db):
    try:
        response = db.get(f"/api/gyms/{GYM_ID}")
        response.raise_for_status()
        data = response.json()["data"]
        current = list(data.get("courtStatus", [0] * COURT_COUNT))
        changed = False

        for i in range(min(COURT_COUNT, len(current))):
            if i >= len(court_states):
                continue
            old = current[i]
            ai  = court_states[i]

            if old in (0, 1) and ai == 2:
                current[i] = 2
                changed = True

            elif old == 2 and ai == 0:
                # AI는 코트 점유를 종료하고 이용 중인 티켓을 완료 처리합니다.
                # 다음 순서 배정과 호출은 현황판 한 곳에서 처리합니다.
                current[i] = 0
                tickets = dict(data.get("courtTickets", {}))
                tickets.pop(str(i), None)
                db.patch(
                    f"/api/gyms/{GYM_ID}",
                    json={"data": {"courtTickets": tickets}},
                ).raise_for_status()
                queue_response = db.get(f"/api/gyms/{GYM_ID}/queue")
                queue_response.raise_for_status()
                for item in queue_response.json():
                    item_data = item.get("data", {})
                    if item_data.get("courtIndex") == i and item_data.get("status") == "playing":
                        db.patch(
                            f"/api/gyms/{GYM_ID}/queue/{item['id']}",
                            json={"data": {"status": "completed", "completedAt": time.time()}},
                        ).raise_for_status()
                print(f"코트 {i+1} → 비었음 (현황판에서 다음 순서 호출)")
                changed = True

        if changed:
            db.patch(
                f"/api/gyms/{GYM_ID}",
                json={"data": {"courtStatus": current}},
            ).raise_for_status()
            print(f"PostgreSQL 업데이트: {current}")

    except Exception as e:
        print(f"PostgreSQL API 오류: {e}")


# ── 디버그 화면 ──────────────────────────────────────────────
def draw_debug(frame, persons):
    overlay = frame.copy()

    # ROI 표시
    for i, roi in enumerate(COURT_ROIS):
        if roi is None:
            continue
        status     = court_states[i] if i < len(court_states) else 0
        fill_color = (0, 0, 255) if status == 2 else (0, 255, 0)
        tmp = overlay.copy()
        cv2.fillPoly(tmp, [roi], fill_color)
        cv2.addWeighted(tmp, 0.15, overlay, 0.85, 0, overlay)
        cv2.polylines(overlay, [roi], True, fill_color, 2)
        cx = int(np.mean(roi[:, 0]))
        cy = int(np.mean(roi[:, 1]))
        label = "경기중" if status == 2 else "비어있음"
        cv2.putText(overlay, f"Court {i+1}: {label}",
                    (cx - 40, cy), cv2.FONT_HERSHEY_SIMPLEX, 0.6,
                    (255, 255, 255), 2)

    # 사람 표시
    for p in persons:
        cv2.rectangle(overlay, (p['x1'], p['y1']), (p['x2'], p['y2']),
                      (0, 165, 255), 2)
        cv2.circle(overlay, (p['cx'], p['cy']), 5, (0, 0, 255), -1)
        cv2.putText(overlay, f"{p['conf']:.0%}",
                    (p['x1'], p['y1'] - 5),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.4, (0, 165, 255), 1)

    # 상태 정보
    cv2.putText(overlay, f"[{GYM_NAME}] 프레임:{frame_count} | 사람:{len(persons)}",
                (10, 25), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 2)
    y = 55
    for i, s in enumerate(court_states):
        color = (0, 0, 255) if s == 2 else (0, 255, 0)
        cv2.putText(overlay, f"Court {i+1}: {'경기중' if s==2 else '비어있음'} ({person_counts[i] if i < len(person_counts) else 0}명)",
                    (10, y), cv2.FONT_HERSHEY_SIMPLEX, 0.5, color, 2)
        y += 22

    return overlay


# ── WebSocket 핸들러 ─────────────────────────────────────────
async def handle_client(websocket, db, model):
    global last_analyze, last_firebase, frame_count
    print(f"카메라 연결됨: {websocket.remote_address}")

    try:
        async for message in websocket:
            if not isinstance(message, bytes):
                continue

            np_arr = np.frombuffer(message, np.uint8)
            frame  = cv2.imdecode(np_arr, cv2.IMREAD_COLOR)
            if frame is None:
                continue

            frame_count += 1
            now = time.time()

            if now - last_analyze >= ANALYZE_INTERVAL:
                last_analyze = now

                persons = detect_persons(model, frame)
                n = max(COURT_COUNT, 1)
                ensure_arrays(n)

                if COURT_ROIS:
                    for i, roi in enumerate(COURT_ROIS):
                        if i >= COURT_COUNT:
                            break
                        count = count_in_court(persons, roi)
                        person_counts[i] = count
                        old = court_states[i]
                        if count > 0:
                            court_states[i] = 2
                            empty_counters[i] = 0
                        else:
                            empty_counters[i] += 1
                            if empty_counters[i] >= EMPTY_CONFIRM_COUNT:
                                court_states[i] = 0
                else:
                    # ROI 없으면 전체 화면 기준 (코트 1개)
                    count = len(persons)
                    person_counts[0] = count
                    if count > 0:
                        court_states[0] = 2
                        empty_counters[0] = 0
                    else:
                        empty_counters[0] += 1
                        if empty_counters[0] >= EMPTY_CONFIRM_COUNT:
                            court_states[0] = 0

                if now - last_firebase >= DATABASE_INTERVAL:
                    last_firebase = now
                    update_database(db)
                    asyncio.create_task(send_tcp_status())

                if frame_count % 10 == 0:
                    print(f"프레임:{frame_count} | 상태:{court_states} | 사람:{person_counts}")

                # 디버그 창
                if SHOW_PREVIEW:
                    debug = draw_debug(frame, persons)
                    cv2.imshow(f"CourtNow AI - {GYM_NAME}", debug)
                    cv2.waitKey(1)

                try:
                    await websocket.send(json.dumps({
                        "court_states": court_states,
                        "person_counts": person_counts,
                        "frame": frame_count,
                    }))
                except Exception:
                    pass

    except websockets.exceptions.ConnectionClosed:
        print("카메라 연결 종료")
    finally:
        if SHOW_PREVIEW:
            cv2.destroyAllWindows()


# ── 메인 ────────────────────────────────────────────────────
async def main():
    global GYM_ID, GYM_NAME, COURT_COUNT, COURT_ROIS

    print("=" * 50)
    print("  CourtNow AI Server")
    print("=" * 50)

    # PostgreSQL API
    print("\n[1/3] PostgreSQL API 연결...")
    db = init_database_api()
    print("[✓] 연결 성공")

    # 체육관 선택
    print("\n[2/3] 체육관 선택...")
    GYM_ID, gym_data = select_gym(db)
    if not GYM_ID:
        return

    GYM_NAME    = gym_data.get("name", "Unknown")
    COURT_COUNT = gym_data.get("courtCount", 1)
    COURT_ROIS  = load_court_rois(gym_data)

    valid_roi = len([r for r in COURT_ROIS if r is not None])
    print(f"\n  체육관  : {GYM_NAME}")
    print(f"  코트 수 : {COURT_COUNT}개")
    if valid_roi > 0:
        print(f"  ROI     : {valid_roi}개 로드됨")
    else:
        print(f"  ROI     : 없음 (전체 화면으로 감지)")

    # YOLO
    print(f"\n[3/3] YOLOv8 로딩...")
    model = YOLO("yolov8n.pt")
    print("[✓] 모델 로드 완료")

    # TCP 중계 서버 연결 시도 (선택사항 — tcp_udp_server.py가 실행 중이어야 함)
    print(f"\n[TCP] 중계 서버 연결 시도 ({TCP_SERVER_HOST}:{TCP_SERVER_PORT})...")
    await connect_tcp()

    # 로컬 IP 출력
    hostname = socket.gethostname()
    local_ip = socket.gethostbyname(hostname)

    print("")
    print("=" * 50)
    print("  카메라 앱 IP 입력란에 아래 주소 입력:")
    print(f"  {local_ip}")
    print("=" * 50)
    print("")
    print(f"[실행 중] 카메라 연결 대기 중... (포트 {PORT})")
    print("  종료: Ctrl+C")
    print("-" * 50)

    async with websockets.serve(
        lambda ws, _=None: handle_client(ws, db, model),
        "0.0.0.0",
        PORT
    ):
        await asyncio.Future()


if __name__ == "__main__":
    asyncio.run(main())
