"""
CourtNow - Firebase courtOrientations 필드 추가 스크립트
기존 체육관 문서에 courtOrientations 배열을 추가합니다.
"""

from db_compat import connect

GYM_ID = "3zxWjfkxNYxUtBgfKqHK"

def main():
    print("=" * 50)
    print("  courtOrientations 필드 추가")
    print("=" * 50)

    db = connect()

    # 모든 gym 문서에 courtOrientations 추가
    gyms = db.collection("gyms").stream()

    for gym in gyms:
        data = gym.to_dict()
        gym_name = data.get("name", "Unknown")
        court_count = data.get("courtCount", 0)

        # 이미 있으면 스킵
        if "courtOrientations" in data:
            print(f"[스킵] {gym_name} - 이미 존재함: {data['courtOrientations']}")
            continue

        # 기본값: 모두 가로 (False)
        orientations = [False] * court_count

        db.collection("gyms").document(gym.id).update({
            "courtOrientations": orientations,
        })
        print(f"[✓] {gym_name} - courtOrientations 추가: {orientations}")

    print("\n[완료] 모든 체육관 업데이트 완료!")

if __name__ == "__main__":
    main()
