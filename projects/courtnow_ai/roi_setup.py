"""
CourtNow - ROI 코트 영역 설정 도구

사용법:
  python roi_setup.py

설정:
  MODE = "image"   → 이미지 파일로 설정 (IMAGE_PATH 지정)
  MODE = "webcam"  → 웹캠으로 설정

조작:
  - 마우스로 코트 꼭짓점 4개 클릭 (시계방향)
  - 'z': 마지막 점 취소
  - 'r': 현재 코트 리셋
  - 's': PostgreSQL API에 저장
  - 'q': 종료
"""

import cv2
import numpy as np
import json
from db_compat import connect

# ============================================================
# ★ 여기만 바꾸세요 ★
# ============================================================
MODE         = "image"      # "image" 또는 "webcam"
IMAGE_PATH   = "court.jpg"  # 이미지 모드일 때 파일명
CAMERA_INDEX = 0            # 웹캠 모드일 때 카메라 번호
# ============================================================

current_points     = []
all_courts         = []
current_court_idx  = 0
total_court_count  = 0


def init_firebase():
    return connect()


def _roi_document(raw):
    """Read the versioned format while retaining older pixel polygons."""
    if isinstance(raw, str):
        try:
            raw = json.loads(raw)
        except json.JSONDecodeError:
            raw = None
    if isinstance(raw, dict) and raw.get("version") == 2:
        return raw
    if isinstance(raw, list):
        return {"version": 2, "courts": {
            str(i): {"normalized": False, "points": points}
            for i, points in enumerate(raw) if points
        }}
    return {"version": 2, "courts": {}}


def normalized_points(points, width, height):
    if width <= 1 or height <= 1 or len(points) != 4:
        raise ValueError("Four points and a valid frame are required")
    polygon = np.asarray(points, dtype=np.float32)
    if not np.isfinite(polygon).all() or abs(cv2.contourArea(polygon)) < 1:
        raise ValueError("ROI polygon is invalid")
    if (polygon < 0).any() or (polygon[:, 0] >= width).any() or (polygon[:, 1] >= height).any():
        raise ValueError("ROI points must be inside the frame")
    return [[float(x / (width - 1)), float(y / (height - 1))] for x, y in polygon]


def roi_for_frame(raw, court_index, width, height):
    entry = _roi_document(raw)["courts"].get(str(court_index))
    if not isinstance(entry, dict):
        return None
    points = np.asarray(entry.get("points", []), dtype=np.float32)
    if points.shape != (4, 2) or not np.isfinite(points).all():
        return None
    if entry.get("normalized"):
        if (points < 0).any() or (points > 1).any():
            return None
        points *= np.array([width - 1, height - 1], dtype=np.float32)
    if abs(cv2.contourArea(points)) < 1:
        return None
    return np.rint(points).astype(np.int32)


# Clockwise, portrait-camera floor guide. Never persisted over calibrated ROIs.
FIXED_ROI_POINTS = ((0.35, 0.30), (0.65, 0.30), (0.92, 0.90), (0.08, 0.90))


def fixed_roi_for_frame(width, height):
    if width <= 1 or height <= 1:
        raise ValueError("Invalid frame dimensions")
    return (np.asarray(FIXED_ROI_POINTS, np.float32)
            * np.asarray([width - 1, height - 1], np.float32))


def analysis_roi(raw, court_index, width, height, mode="fixed"):
    if mode == "fixed":
        return fixed_roi_for_frame(width, height)
    if mode == "saved":
        return roi_for_frame(raw, court_index, width, height)
    raise ValueError("COURTNOW_ROI_MODE must be fixed or saved")


def updated_roi(raw, court_index, points, width, height):
    document = _roi_document(raw)
    document["courts"][str(court_index)] = {
        "normalized": True,
        "points": normalized_points(points, width, height),
    }
    return json.dumps(document, ensure_ascii=False)


class LiveROIEditor:
    """Freeze one received phone frame and collect its four court corners."""

    def __init__(self):
        self.frame = None
        self.points = []

    @property
    def active(self):
        return self.frame is not None

    def start(self, frame):
        self.frame = frame.copy()
        self.points = []

    def cancel(self):
        self.frame = None
        self.points = []

    def on_mouse(self, event, x, y, flags, param):
        if event == cv2.EVENT_LBUTTONDOWN and self.active and len(self.points) < 4:
            self.points.append((x, y))

    def draw(self):
        overlay = self.frame.copy()
        for point in self.points:
            cv2.circle(overlay, point, 5, (0, 255, 255), -1)
        if len(self.points) > 1:
            cv2.polylines(overlay, [np.asarray(self.points, np.int32)],
                          len(self.points) == 4, (0, 255, 255), 2)
        cv2.putText(overlay, f"ROI: {len(self.points)}/4 | Click floor corners in order",
                    (10, 30), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 2)
        return overlay


class ROIEditorControls:
    """Mouse toolbar above the image; stored ROI points remain image-relative."""

    toolbar_height = 92
    actions = ("edit", "save", "undo", "cancel")
    labels = ("SET ROI / REDRAW", "SAVE ROI", "UNDO POINT", "CANCEL")

    def __init__(self, editor):
        self.editor = editor
        self.width = 0
        self.height = 0
        self.pending_action = None
        self.message = ""

    def enabled(self, action):
        return (action == "edit"
                or (self.editor.active and action == "save" and len(self.editor.points) == 4)
                or (self.editor.active and action == "undo" and bool(self.editor.points))
                or (self.editor.active and action == "cancel"))

    def on_mouse(self, event, x, y, flags, param):
        if event != cv2.EVENT_LBUTTONDOWN or not 0 <= x < self.width:
            return
        if 8 <= y < 48:
            action = self.actions[min(x * len(self.actions) // self.width, 3)]
            if self.enabled(action):
                self.pending_action = action
            return
        if self.toolbar_height <= y < self.toolbar_height + self.height:
            self.editor.on_mouse(event, x, y - self.toolbar_height, flags, param)

    def consume_action(self):
        action, self.pending_action = self.pending_action, None
        return action

    def draw(self, preview):
        self.height, self.width = preview.shape[:2]
        toolbar = np.full((self.toolbar_height, self.width, 3), (28, 28, 28), np.uint8)
        for index, (action, label) in enumerate(zip(self.actions, self.labels)):
            left = index * self.width // len(self.actions)
            right = (index + 1) * self.width // len(self.actions)
            color = (95, 95, 95) if self.enabled(action) else (45, 45, 45)
            if action == "edit" and self.editor.active:
                color = (0, 125, 175)
            cv2.rectangle(toolbar, (left + 4, 8), (right - 4, 47), color, -1)
            scale = min(0.55, max(0.2, (right - left - 16) / max(len(label) * 12, 1)))
            text_color = (255, 255, 255) if self.enabled(action) else (125, 125, 125)
            cv2.putText(toolbar, label, (left + 10, 33), cv2.FONT_HERSHEY_SIMPLEX,
                        scale, text_color, 1, cv2.LINE_AA)
        status = (f"EDIT ROI: {len(self.editor.points)}/4 points | Click four floor corners, then SAVE ROI"
                  if self.editor.active else "LIVE | Click SET ROI / REDRAW to replace the current ROI")
        cv2.putText(toolbar, self.message or status, (10, 73),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 230, 255), 1, cv2.LINE_AA)
        return np.vstack((toolbar, preview))


def select_gym(db):
    print("\n[체육관 목록]")
    gyms = list(db.collection("gyms").stream())

    if not gyms:
        print("  등록된 체육관이 없습니다!")
        return None, None

    for i, gym in enumerate(gyms):
        data = gym.to_dict()
        name = data.get("name", "Unknown")
        cc   = data.get("courtCount", 0)
        has_roi = bool(data.get("courtROI", ""))
        status  = "ROI 설정됨" if has_roi else "ROI 미설정"
        print(f"  [{i + 1}] {name} (코트 {cc}개, {status})")

    while True:
        try:
            idx = int(input("\n체육관 번호 선택: ")) - 1
            if 0 <= idx < len(gyms):
                gym  = gyms[idx]
                data = gym.to_dict()
                print(f"\n[✓] '{data.get('name')}' 선택됨")
                return gym.id, data
        except ValueError:
            pass
        print("  잘못된 번호입니다.")


def mouse_callback(event, x, y, flags, param):
    global current_points, all_courts, current_court_idx, total_court_count

    if event != cv2.EVENT_LBUTTONDOWN:
        return
    if current_court_idx >= total_court_count:
        return

    current_points.append((x, y))
    print(f"    점 {len(current_points)}/4: ({x}, {y})")

    if len(current_points) == 4:
        all_courts.append(list(current_points))
        print(f"\n  [✓] {current_court_idx + 1}번 코트 완성!")
        current_points     = []
        current_court_idx += 1

        if current_court_idx < total_court_count:
            print(f"  → {current_court_idx + 1}번 코트를 그려주세요 (점 4개)")
        else:
            print(f"\n  [완료] 모든 코트 설정 완료! 's'로 저장하세요.")


def draw_overlay(frame):
    overlay = frame.copy()

    colors = [
        (0, 255, 0), (255, 0, 0), (0, 0, 255),
        (255, 255, 0), (0, 255, 255), (255, 0, 255),
        (128, 255, 0), (0, 128, 255), (255, 0, 128),
        (128, 128, 255), (255, 128, 128), (128, 255, 128),
    ]

    # 완성된 코트
    for i, court in enumerate(all_courts):
        color = colors[i % len(colors)]
        pts   = np.array(court, np.int32).reshape((-1, 1, 2))

        tmp = overlay.copy()
        cv2.fillPoly(tmp, [pts], color)
        cv2.addWeighted(tmp, 0.2, overlay, 0.8, 0, overlay)
        cv2.polylines(overlay, [pts], True, color, 2)

        cx = int(np.mean([p[0] for p in court]))
        cy = int(np.mean([p[1] for p in court]))
        cv2.putText(overlay, f"Court {i + 1}", (cx - 30, cy),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.7, color, 2)

    # 현재 찍는 중인 점들
    if current_points:
        color = colors[current_court_idx % len(colors)]
        for j, pt in enumerate(current_points):
            cv2.circle(overlay, pt, 6, color, -1)
            cv2.putText(overlay, str(j + 1), (pt[0] + 8, pt[1] - 8),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.5, color, 2)
        for j in range(len(current_points) - 1):
            cv2.line(overlay, current_points[j], current_points[j + 1], color, 2)

    # 상태 텍스트
    if current_court_idx < total_court_count:
        status = (f"Court {current_court_idx + 1}/{total_court_count}"
                  f" | Point {len(current_points)}/4")
    else:
        status = f"All {total_court_count} courts done! Press 's' to save"

    cv2.putText(overlay, status, (10, 30),
                cv2.FONT_HERSHEY_SIMPLEX, 0.7, (255, 255, 255), 2)
    cv2.putText(overlay, "'z'=Undo  'r'=Reset  's'=Save  'q'=Quit",
                (10, 60), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (200, 200, 200), 1)

    return overlay


def main():
    global current_points, all_courts, current_court_idx, total_court_count

    print("=" * 50)
    print("  CourtNow ROI 코트 영역 설정 도구")
    print(f"  모드: {MODE}")
    print("=" * 50)

    # Firebase
    print("\n[1/3] Firebase 연결...")
    db = init_firebase()
    print("[✓] 연결 성공")

    # 체육관 선택
    print("\n[2/3] 체육관 선택...")
    gym_id, gym_data = select_gym(db)
    if not gym_id:
        return

    gym_name          = gym_data.get("name", "Unknown")
    total_court_count = gym_data.get("courtCount", 0)

    # 기존 ROI 확인
    existing = gym_data.get("courtROI", "")
    if existing:
        ans = input(f"\n  '{gym_name}' 기존 ROI가 있습니다. 새로 설정할까요? (y/n): ").strip().lower()
        if ans != 'y':
            print("  기존 설정을 유지합니다.")
            return

    # 영상 소스
    print(f"\n[3/3] 영상 소스 준비...")
    cap        = None
    base_frame = None

    if MODE == "image":
        base_frame = cv2.imread(IMAGE_PATH)
        if base_frame is None:
            print(f"[✗] 이미지를 열 수 없습니다: {IMAGE_PATH}")
            print(f"    courtnow_ai 폴더에 '{IMAGE_PATH}' 파일을 넣어주세요.")
            return
        print(f"[✓] 이미지 로드: {IMAGE_PATH}")
    else:
        cap = cv2.VideoCapture(CAMERA_INDEX)
        if not cap.isOpened():
            print("[✗] 웹캠을 열 수 없습니다!")
            return
        print("[✓] 웹캠 연결 완료")

    # 윈도우
    window_name = f"ROI Setup - {gym_name}"
    cv2.namedWindow(window_name, cv2.WINDOW_NORMAL)
    cv2.resizeWindow(window_name, 960, 720)
    cv2.setMouseCallback(window_name, mouse_callback)

    current_points    = []
    all_courts        = []
    current_court_idx = 0

    print(f"\n[안내] '{gym_name}' 코트 {total_court_count}개 설정")
    print(f"  1번 코트부터 꼭짓점 4개를 시계방향으로 클릭하세요.\n")

    while True:
        if MODE == "image":
            frame = base_frame.copy()
        else:
            ret, frame = cap.read()
            if not ret:
                continue

        overlay = draw_overlay(frame)
        cv2.imshow(window_name, overlay)

        key = cv2.waitKey(30) & 0xFF

        # z: 마지막 점 취소
        if key == ord('z'):
            if current_points:
                removed = current_points.pop()
                print(f"    점 취소: ({removed[0]}, {removed[1]})")

        # r: 현재 코트 리셋
        elif key == ord('r'):
            if current_points:
                current_points = []
                print(f"  [{current_court_idx + 1}번 코트] 점 초기화")
            elif all_courts:
                all_courts.pop()
                current_court_idx -= 1
                print(f"  [{current_court_idx + 1}번 코트] 삭제됨, 다시 그려주세요")

        # s: Firebase에 저장
        elif key == ord('s'):
            if not all_courts:
                print("  [⚠] 설정된 코트가 없습니다!")
                continue

            # Firebase는 중첩 배열을 지원 안 해서 JSON 문자열로 저장
            roi_list = []
            for court in all_courts:
                if court:
                    roi_list.append([[int(p[0]), int(p[1])] for p in court])
                else:
                    roi_list.append([])

            # Store coordinates relative to the image and retain any other ROI.
            source = base_frame if MODE == "image" else frame
            height, width = source.shape[:2]
            roi_json = gym_data.get("courtROI", "")
            for index, court in enumerate(roi_list):
                if court:
                    roi_json = updated_roi(roi_json, index, court, width, height)

            db.collection("gyms").document(gym_id).update({
                "courtROI": roi_json,
            })

            print(f"\n[✓] Firebase 저장 완료! ({gym_name})")
            print(f"    {len([c for c in roi_list if c])}개 코트 영역 저장됨\n")

        # q: 종료
        elif key == ord('q'):
            break

    if cap:
        cap.release()
    cv2.destroyAllWindows()
    print("\n[종료]")


if __name__ == "__main__":
    main()
