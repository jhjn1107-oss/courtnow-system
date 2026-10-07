"""
CourtNow - HSV 색상 보정 도구 (체육관별)
체육관을 선택하고 웹캠으로 코트를 보면서 HSV 값을 조정합니다.
조정한 값은 Firebase에 해당 체육관 문서에 자동 저장됩니다.

사용법:
  python hsv_tuner.py

조작:
  - 슬라이더로 HSV 범위 조정
  - 흰색으로 표시되는 부분이 코트 영역
  - 코트 바닥만 흰색으로 나오도록 조정
  - 'r' 키: 현재 값으로 코트 영역 감지 테스트
  - 's' 키: 현재 HSV 값을 Firebase에 저장
  - 'q' 키: 종료
"""

import cv2
import numpy as np
from db_compat import connect

CAMERA_INDEX = 0


def nothing(x):
    pass


def init_firebase():
    return connect()


def select_gym(db):
    """Firebase에서 체육관 목록을 가져와서 선택"""
    print("\n[체육관 목록]")
    gyms = list(db.collection("gyms").stream())

    if not gyms:
        print("  등록된 체육관이 없습니다!")
        return None, None

    for i, gym in enumerate(gyms):
        data = gym.to_dict()
        name = data.get("name", "Unknown")
        hsv_lower = data.get("hsvLower", None)
        hsv_upper = data.get("hsvUpper", None)

        if hsv_lower and hsv_upper:
            status = f"HSV 설정됨 [{hsv_lower}] ~ [{hsv_upper}]"
        else:
            status = "HSV 미설정 (기본값 사용)"

        print(f"  [{i + 1}] {name} - {status}")

    while True:
        try:
            choice = int(input("\n체육관 번호 선택: ")) - 1
            if 0 <= choice < len(gyms):
                gym = gyms[choice]
                data = gym.to_dict()
                print(f"\n[✓] '{data.get('name')}' 선택됨")
                return gym.id, data
            else:
                print("  잘못된 번호입니다.")
        except ValueError:
            print("  숫자를 입력하세요.")


def main():
    print("=" * 50)
    print("  CourtNow HSV 색상 보정 도구")
    print("  (체육관별 코트 색상 설정)")
    print("=" * 50)

    # Firebase 연결
    print("\n[1/3] Firebase 연결...")
    db = init_firebase()
    print("[✓] 연결 성공")

    # 체육관 선택
    print("\n[2/3] 체육관 선택...")
    gym_id, gym_data = select_gym(db)
    if not gym_id:
        return

    gym_name = gym_data.get("name", "Unknown")

    # 기존 HSV 값 불러오기 (없으면 기본값)
    h_low = gym_data.get("hsvLower", [35, 50, 50])[0]
    s_low = gym_data.get("hsvLower", [35, 50, 50])[1]
    v_low = gym_data.get("hsvLower", [35, 50, 50])[2]
    h_high = gym_data.get("hsvUpper", [85, 255, 255])[0]
    s_high = gym_data.get("hsvUpper", [85, 255, 255])[1]
    v_high = gym_data.get("hsvUpper", [85, 255, 255])[2]

    print(f"  현재 HSV: [{h_low},{s_low},{v_low}] ~ [{h_high},{s_high},{v_high}]")

    # 웹캠
    print(f"\n[3/3] 웹캠 연결...")
    cap = cv2.VideoCapture(CAMERA_INDEX)
    if not cap.isOpened():
        print("[✗] 웹캠을 열 수 없습니다!")
        return
    print("[✓] 웹캠 연결 완료")

    # 윈도우 & 슬라이더
    window_name = f"HSV Tuner - {gym_name}"
    cv2.namedWindow(window_name, cv2.WINDOW_NORMAL)
    cv2.resizeWindow(window_name, 900, 500)

    cv2.createTrackbar("H Low", window_name, h_low, 179, nothing)
    cv2.createTrackbar("H High", window_name, h_high, 179, nothing)
    cv2.createTrackbar("S Low", window_name, s_low, 255, nothing)
    cv2.createTrackbar("S High", window_name, s_high, 255, nothing)
    cv2.createTrackbar("V Low", window_name, v_low, 255, nothing)
    cv2.createTrackbar("V High", window_name, v_high, 255, nothing)

    print(f"\n[실행 중] '{gym_name}' HSV 조정 중...")
    print("  's'=Firebase에 저장  'r'=감지 테스트  'q'=종료\n")

    while True:
        ret, frame = cap.read()
        if not ret:
            continue

        # 슬라이더 값 읽기
        h_low = cv2.getTrackbarPos("H Low", window_name)
        h_high = cv2.getTrackbarPos("H High", window_name)
        s_low = cv2.getTrackbarPos("S Low", window_name)
        s_high = cv2.getTrackbarPos("S High", window_name)
        v_low = cv2.getTrackbarPos("V Low", window_name)
        v_high = cv2.getTrackbarPos("V High", window_name)

        lower = np.array([h_low, s_low, v_low])
        upper = np.array([h_high, s_high, v_high])

        # HSV 변환 & 마스크
        hsv = cv2.cvtColor(frame, cv2.COLOR_BGR2HSV)
        mask = cv2.inRange(hsv, lower, upper)

        # 노이즈 제거
        kernel = cv2.getStructuringElement(cv2.MORPH_RECT, (5, 5))
        mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, kernel, iterations=2)
        mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, kernel, iterations=1)

        # 마스크 적용 결과
        result = cv2.bitwise_and(frame, frame, mask=mask)

        # 정보 표시
        info_frame = frame.copy()
        cv2.putText(info_frame, f"Gym: {gym_name}", (10, 25),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 255), 2)
        cv2.putText(info_frame, f"H: {h_low}-{h_high}", (10, 50),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 0), 1)
        cv2.putText(info_frame, f"S: {s_low}-{s_high}", (10, 70),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 0), 1)
        cv2.putText(info_frame, f"V: {v_low}-{v_high}", (10, 90),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 0), 1)
        cv2.putText(info_frame, "'s'=Save  'r'=Detect  'q'=Quit", (10, 115),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.4, (255, 255, 255), 1)

        # 마스크를 컬러로
        mask_bgr = cv2.cvtColor(mask, cv2.COLOR_GRAY2BGR)

        # 3개 화면 나란히
        combined = np.hstack([info_frame, mask_bgr, result])

        cv2.imshow(window_name, combined)

        key = cv2.waitKey(1) & 0xFF

        # 'r' - 코트 영역 감지 테스트
        if key == ord('r'):
            contours, _ = cv2.findContours(
                mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
            contours = sorted(contours, key=cv2.contourArea, reverse=True)

            h_frame, w_frame = frame.shape[:2]
            min_area = (h_frame * w_frame) * 0.01
            court_count = 0

            test_frame = frame.copy()
            colors = [
                (0, 255, 0), (255, 0, 0), (0, 0, 255),
                (255, 255, 0), (0, 255, 255), (255, 0, 255),
            ]

            for i, c in enumerate(contours):
                area = cv2.contourArea(c)
                if area > min_area:
                    court_count += 1
                    color = colors[i % len(colors)]
                    cv2.drawContours(test_frame, [c], -1, color, 3)

                    M = cv2.moments(c)
                    if M["m00"] > 0:
                        cx = int(M["m10"] / M["m00"])
                        cy = int(M["m01"] / M["m00"])
                        cv2.putText(test_frame, f"Court {court_count}",
                                    (cx - 30, cy),
                                    cv2.FONT_HERSHEY_SIMPLEX, 0.7, color, 2)

            cv2.putText(test_frame, f"Courts: {court_count}", (10, 30),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.8, (0, 255, 0), 2)
            print(f"[감지] 코트 {court_count}개 발견")
            cv2.imshow("Court Detection", test_frame)

        # 's' - Firebase에 저장
        if key == ord('s'):
            hsv_lower = [h_low, s_low, v_low]
            hsv_upper = [h_high, s_high, v_high]

            db.collection("gyms").document(gym_id).update({
                "hsvLower": hsv_lower,
                "hsvUpper": hsv_upper,
            })

            print(f"\n[✓] Firebase 저장 완료! ({gym_name})")
            print(f"    hsvLower: {hsv_lower}")
            print(f"    hsvUpper: {hsv_upper}\n")

        # 'q' - 종료
        if key == ord('q'):
            break

    cap.release()
    cv2.destroyAllWindows()
    print(f"\n[종료] {gym_name} HSV 설정 완료")


if __name__ == "__main__":
    main()
