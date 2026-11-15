\

## 반영한 파일

| 파일 | 변경 내용 |
|---|---|
| `roi_setup.py` | 세로 화면 기준 정규화 사다리꼴, 고정/저장 ROI 선택, 기존 편집기 유지 |
| `detect.py` | YOLOv8 Pose 발목 신뢰성 검사, 박스 하단 중앙점 판정, 전체/내부 인원 분리, GPU/CPU 복구 유지, 최신 프레임 수신, 작업 스레드 추론/HTTP, 판정 로그 |
| `court_observation.py` | 1~3명/4명 이상 범주별 3회 확인, 양방향 전환, 30초 연속 빈 코트, 장애 시 확인 초기화 |
| `api_server.py` | 관측 유효시간, 예약과 충돌 없는 상태/관측 동시 반영, 빈 코트 AI 결과로 호출 예약을 지우지 않는 보호 |
| `.env.example` | 전시 모드와 ROI/모델 실행 옵션 예시 |
| `../courtnow_shared/lib/courtnow_api.dart` | 공통 AI 상태 문구와 전체/내부 인원 표시 |
| `../courtnow_display/lib/main.dart` | 전시/일반 현황판 AI 상태와 두 인원수 표시 |
| `../courtnow_kiosk/lib/kiosk_screen.dart` | 전시/일반 키오스크 AI 상태와 두 인원수 표시 |
| `../courtnow_camera/lib/main.dart` | 세로 촬영 고정, 송신 영상 회전, 실제 미리보기 영역의 ROI, 서버 ROI 수신, 수동 연결 해제 후 재접속 방지 |
| `test_ai_regression.py`, `test_demo_mode.py`, `test_exhibition.py` | 기존 회귀 테스트 갱신 및 전시/안정성 테스트 |
| `../courtnow_display/test/demo_mode_test.dart`, `../courtnow_kiosk/test/demo_mode_test.dart` | 상태 문구 갱신, 전체/내부 인원과 경기 시작 표시 검증 |
| `LOCAL_STACK.md` | 실행 및 현장 검증 안내 갱신 |

기존 전시 모드의 서버 제한, 숨겨진 코트 보호, 관리자 수동 배정 정책과 예약 계약을 재사용했다.
실제 `.env`, DB 스키마와 운영 PostgreSQL 데이터는 수정하지 않았다. 기존 `yolov8n.pt`도 유지했다.
실제 API/AI 서버를 실행하거나 휴대폰 앱을 설치하지 않았다.

## 핵심 계약

- 기본 ROI: 위 `(0.35,0.30)–(0.65,0.30)`, 아래 `(0.08,0.90)–(0.92,0.90)`.
- 판정점은 항상 바운딩박스 `(cx,y2)`. 경계도 내부다. 발목 좌표는 발의 신뢰성 검사에만 쓴다.
- 전체 감지 인원에는 발 위치가 불확실한 검출도 포함한다. 이미 사용 중/경기 시작이 확인된 상태에서 발이 가려지면 최대 30초 동안 기존 상태를 유지하고 내부 인원은 `null` 및 `확인 중`으로 표시한다. 30초가 지나도 불확실하면 `AI 확인 불가`로 전환한다. 시작 직후 또는 사용 가능 상태에서는 이 유예로 사용 중을 새로 확정하지 않는다.
- 가림 중에는 빈 코트 타이머를 초기화하고 인원수에 따른 상태 전환을 중단한다. 같은 인원 범주의 유효 감지가 3회 연속 확인되면 정상 판정을 재개한다. 잠깐 회복한 1~2회 감지로 30초 유예가 연장되지는 않는다. 카메라 연결 끊김, YOLO 오류, ROI 오류에는 유예가 적용되지 않는다.
- 처음 빈 화면 및 장애 후 빈 화면은 30초간 확인한다. 비어 있음으로 조기 복구하지 않는다.
- `courtStatus`는 0/1/2를 유지한다. `courtObservation[index].occupancy`가 `empty`/`occupied`/`playing`을 구분한다.
- `lastSeen`은 서버가 부여한다. 6초 이상 갱신이 없으면 조회와 예약/자동 배정 모두 AI 확인 불가로 처리한다.
- `COURTNOW_DEMO_MODE=1`은 서버 응답 메타데이터로만 표시 범위를 제한한다. 2~6번 코트의 저장 데이터와 예약을 줄이거나 삭제하지 않는다. `0`으로 서버를 재시작하면 6개 코트로 돌아간다.
- 기본 모델은 `yolov8n-pose.pt`. 미리 준비하지 않으면 최초 실행 때 다운로드가 필요하다. 일반 검출 모델로 지정하면 발 신뢰성을 확인할 수 없어 사람이 보이는 분석은 확인 불가가 된다.
- 발목 신뢰도 기반 검사는 가림의 완벽한 판별을 보장하지 않는다. 실제 장비와 조명에서 확인해야 한다. [Ultralytics Pose 공식 문서](https://docs.ultralytics.com/tasks/pose/).

## 실행한 검증

- Python 75개 통과: 메모리 SQLite API 테스트, ROI/상태 머신, 가림 신뢰도, 장애 복구, 선택적 TCP 타임아웃, 최신 프레임 교체/오래된 프레임 폐기.
- 현황판 Flutter 테스트 8개 통과.
- 키오스크 Flutter 테스트 8개 통과.
- 카메라 앱 기존 생성 테스트 1개 통과. 이 테스트는 실물 카메라를 검증하지 않는다.
- 현황판과 키오스크 모두 `flutter build web --no-pub` 성공. 결과는 각 앱의 `build/web`에 있다.
- Flutter 3개 앱의 정적 분석에서 오류 0개. 기존 코드의 불필요한 cast와 deprecated API 등 경고/안내는 남아 있다. shared 폴더의 독립 분석에서는 http import가 해결되지 않아 앱 빌드/테스트의 의존성으로 확인했다.
- `git diff --check` 통과. CRLF 변환 안내는 있음.

요청한 몸/발 분리, ROI 상단의 좁은 영역, 경계, 3→4명, 4→3명, 연속 30초 빈 코트,
연결 오류 후 복구, 전시 모드 활성/비활성은 합성 좌표·가짜 카메라·메모리 DB로 검증했다.
실제 GPU/YOLO 추론 정확도, 모델 다운로드, Android 회전/가이드 일치, PostgreSQL 동시 예약·행 잠금,
실제 장비의 30초 촬영 및 연결 복구는 실행하지 않았다.

## 실행

기존 `.env`의 DB/내부 키 설정을 유지한다. 서버용 PowerShell:

```powershell
cd E:\CourtNow\projects\courtnow_ai
$env:COURTNOW_DEMO_MODE = "1"
.\.venv-win\Scripts\python.exe -B -m uvicorn api_server:app --host 0.0.0.0 --port 8000
```

별도 PowerShell에서 AI:

```powershell
cd E:\CourtNow\projects\courtnow_ai
$env:COURTNOW_API_URL = "http://127.0.0.1:8000"
$env:COURTNOW_ROI_MODE = "fixed"
$env:COURTNOW_TCP_RELAY_ENABLED = "0"
$env:COURTNOW_YOLO_MODEL = "yolov8n-pose.pt"
.\.venv-win\Scripts\python.exe -B detect.py
```

체육관을 선택하고 새로 빌드한 카메라 앱을 연결한다. USB 연결/웹 화면 제공 명령과 Flutter 빌드는
`LOCAL_STACK.md`를 따른다. 전시 모드를 끄려면 API의 `COURTNOW_DEMO_MODE=0`으로 재시작하고
AI 및 화면도 다시 시작한다. 저장된 수동 ROI를 쓰려면 AI에서 `COURTNOW_ROI_MODE=saved`를 지정한다.

테스트 재실행:

```powershell
cd E:\CourtNow\projects\courtnow_ai
.\.venv-win\Scripts\python.exe -B -m unittest test_demo_mode test_ai_regression test_exhibition -q
```

Flutter 앱 폴더 각각에서 `E:\CourtNow\flutter\bin\flutter.bat test --no-pub`를 실행한다.
Flutter 실행 중 Git을 찾지 못하면 설치된 Git의 `cmd` 디렉터리를 해당 터미널 PATH에 추가한다.
