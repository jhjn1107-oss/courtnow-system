# CourtNow API 배포 준비

FastAPI 백엔드는 이 폴더의 `api_server.py`에 있으며 PostgreSQL을 사용합니다.
Flutter 앱의 API 주소는 실행 시 `COURTNOW_API_URL`로 지정합니다.

## Ubuntu에서 실행

GitHub에서 프로젝트를 복제한 후 `projects/courtnow_ai` 폴더로 이동합니다.
PostgreSQL 사용자와 데이터베이스를 준비하고 `.env.example`을 참고하여
이 폴더에 `.env`를 만듭니다. 실제 비밀번호와 키는 `.env`에만 입력하고
GitHub에는 올리지 않습니다.

```bash
cd ~/CourtNow/projects/courtnow_ai
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
uvicorn api_server:app --host 0.0.0.0 --port 8000
```

`bash start_api.sh`도 같은 API를 시작합니다. 최초 실행 시 PostgreSQL에
연결하여 필요한 테이블을 생성하므로 데이터베이스가 먼저 준비되어야 합니다.

API 상태 확인 주소는 `/health`입니다. 실제 기기에서 Flutter 앱을 실행할 때는
접속 가능한 서버 주소를 `COURTNOW_API_URL`로 전달해야 합니다.

## 졸업작품 전시: 1번 코트만 운영

`COURTNOW_DEMO_MODE=1`은 FastAPI 프로세스의 실행 옵션입니다. 서버가 체육관
응답의 `data.demoMode`로 모드를 전달하므로 Flutter에 별도의 전시 모드 빌드
옵션을 줄 필요가 없습니다. API 주소만 지정합니다. 서버를 재시작해 모드를
바꾼 뒤에는 키오스크/현황판도 새로고침합니다.

전시 모드에서는 1번 코트(배열 인덱스 0)만 예약·빠른 예약·자동 호출·수동 배정할
수 있습니다. 2~6번의 대기열 생성·수정·삭제, 상태·예약 티켓 변경, 전체 체육관 삭제는
서버에서 거부합니다. 기존 2~6번 예약의 호출 만료도 중단합니다. 공통 대기열
`courtIndex=-1`은 유지하되 배정 대상은 1번뿐입니다.

DB의 `courtCount`, 상태 배열, 기존 예약과 대기열은 줄이거나 삭제하지 않습니다.
전시 모드 시작은 테이블 생성과 기본 체육관 시드도 실행하지 않으므로 기존 DB가
준비되어 있어야 합니다. `COURTNOW_DEMO_MODE=0`으로 API를 다시 실행하면 원래의
다중 코트 운영과 만료 규칙이 재개됩니다. 이때 전시 동안 만료 시각이 지난 호출은
기존 규칙대로 처리될 수 있습니다. 일반 모드의 기존 초기화 코드는 유지됩니다.

### Windows PowerShell 실행 예시

아래는 실제 DB에 연결하는 운영 명령입니다. 실행하면 기존 상태 갱신·예약·호출 만료가
발생할 수 있으므로, 테스트 승인을 받은 뒤 실행합니다. 기존 API/AI와 같은 포트에
중복 실행하지 않습니다. `.env`와 DB 스키마를 수정할 필요는 없습니다.

API용 터미널:

```powershell
cd E:\CourtNow\projects\courtnow_ai
$env:COURTNOW_DEMO_MODE = "1"
.\.venv-win\Scripts\python.exe -B -m uvicorn api_server:app --host 127.0.0.1 --port 8000
```

`http://127.0.0.1:8000/health`에서 `demoMode: true`를 확인합니다.

AI용 별도 터미널:

```powershell
cd E:\CourtNow\projects\courtnow_ai
$env:COURTNOW_TCP_RELAY_ENABLED = "0"
$env:COURTNOW_CAMERA_COURT = "1"
$env:COURTNOW_API_URL = "http://127.0.0.1:8000"
.\.venv-win\Scripts\python.exe -B detect.py
```

체육관을 선택하면 서버가 전시 모드인 경우 담당 코트는 1번으로 고정됩니다.
서버가 전시 모드이면 AI도 TCP 전달을 강제로 비활성화합니다.
CUDA가 사용 가능하면 기존 코드대로 GPU 0에서 추론합니다. TCP/UDP 중계 서버는
실행하지 않습니다. 시작 로그의 `GPU 0`과 실제 분석 로그의 `device=0`을 확인합니다.

카메라 앱은 초기화가 끝나면 `127.0.0.1:8765`로 자동 연결하고 전송합니다.
수정된 앱을 빌드·설치해야 적용됩니다. 최초 USB 디버깅 승인과 카메라 권한 허용은 필요합니다.
`Start-CourtNow.cmd`로 실행한 감독 프로그램은 USB 기기 한 대의 연결을 확인하며
8765 포트 reverse를 자동 적용하고, USB 재연결 시에도 복구합니다.
ADB가 없거나 기기 승인이 안 되어도 서버는 계속 실행하며 상태를 supervisor.log에 남깁니다.
USB 기기를 여러 대 연결하면 한 대만 연결해야 합니다. Wi-Fi ADB 기기는 자동 대상으로 삼지 않습니다.
앱의 주소 입력칸은 수동 Wi-Fi 연결이 필요할 때 사용할 수 있습니다.

감독 프로그램 없이 수동으로 연결할 때는 다음을 사용합니다.

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" devices
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" -s <기기ID> reverse tcp:8765 tcp:8765
```

앱 기본 주소는 `127.0.0.1`입니다. 수동 연결에서는 USB를 다시 연결하면 reverse 설정도
다시 적용합니다. 우선 2fps를 사용하고, 연결 중에는 카메라 앱을 전경에 유지합니다.

현황판/키오스크 웹 빌드:

```powershell
cd E:\CourtNow\projects\courtnow_display
E:\CourtNow\flutter\bin\flutter.bat build web --no-pub --dart-define=COURTNOW_API_URL=http://127.0.0.1:8000
cd E:\CourtNow\projects\courtnow_kiosk
E:\CourtNow\flutter\bin\flutter.bat build web --no-pub --dart-define=COURTNOW_API_URL=http://127.0.0.1:8000
```

빌드 후 각각 별도 터미널에서 로컬로 엽니다.

```powershell
E:\CourtNow\projects\courtnow_ai\.venv-win\Scripts\python.exe -B -m http.server 8081 --bind 127.0.0.1 --directory E:\CourtNow\projects\courtnow_display\build\web
# 다른 터미널:
E:\CourtNow\projects\courtnow_ai\.venv-win\Scripts\python.exe -B -m http.server 8082 --bind 127.0.0.1 --directory E:\CourtNow\projects\courtnow_kiosk\build\web
```

현황판은 `http://127.0.0.1:8081`, 키오스크는 `http://127.0.0.1:8082`입니다.
웹 키오스크의 UDP 리스너는 전시 모드에서 시작하지 않고 REST 조회를 사용합니다.

### 촬영 및 시연 순서

1. 새 카메라 앱을 빌드해 휴대폰을 **세로로 고정**하고, 노트북 영상에서 사람이 똑바로 보이는지 확인합니다.
   거리는 2~3m를 출발점으로 조정하되, 가장 가까운 시연 위치에서도 머리·발끝·주변
   바닥이 모두 보여야 합니다. 정확한 거리는 렌즈와 촬영 공간에 따라 달라집니다.
2. 역광을 피하고 사람과 바닥이 구분되는 조명을 확보합니다. 카메라를 조금 아래로
   향하되 지나치게 낮게 두어 상체가 잘리지 않게 합니다.
3. 기본 `COURTNOW_ROI_MODE=fixed`에서는 정규화 좌표 `(0.35,0.30)`, `(0.65,0.30)`,
   `(0.92,0.90)`, `(0.08,0.90)`의 사다리꼴을 표시합니다. 휴대폰 화면과 서버가 같은 ROI를
   사용하며 화면을 잘라 확대하지 않습니다. 사다리꼴에 맞춰 카메라 위치와 각도를 조절합니다.
   기존 수동 설정은 `SET ROI / REDRAW` → 모서리 4개 → `SAVE ROI`로 계속 사용할 수 있습니다.
   저장하면 해당 AI 세션은 저장 ROI를 사용합니다. 재시작 후에도 사용하려면
   `COURTNOW_ROI_MODE=saved`를 지정합니다. 기본 사다리꼴은 저장된 ROI를 덮어쓰지 않습니다.
4. 전신, 상체 일부 가림, 하체만 보이는 조건을 각각 시험하고, 사람 박스 생성 여부와
   전체/ROI 내부 인원수를 따로 기록합니다. 기본 모델은 `yolov8n-pose.pt`입니다.
   기존 `yolov8n.pt`는 삭제하지 않습니다. 새 가중치가 없으면 최초 실행 때 Ultralytics가
   다운로드하므로 전시 전에 인터넷이 있는 환경에서 준비합니다. GPU 선택과 CPU 복구를 유지합니다.
   양쪽 발목 신뢰도 0.5 이상, 박스 내부 하단 위치, 프레임 잘림 여부로 발 위치의 신뢰성을
   검사합니다. 실제 다각형 판정점은 발목 좌표가 아닌 **박스 하단 중앙점 `(cx,y2)`**입니다.
   발이 불확실한 검출이 있으면 내부 인원을 확정하지 않고 빈 코트 타이머도 초기화합니다.
   이미 사용 중/경기 시작이라면 최대 30초 동안 기존 상태를 유지하며 인원수는 `확인 중`으로
   표시합니다. 유효 감지 3회 후 정상 판정을 재개하고, 30초 이상 불확실하면 `AI 확인 불가`로
   전환합니다. 카메라 연결 끊김과 추론 오류는 즉시 확인 불가입니다.
   이는 보수적인 휴리스틱이며 가림을 완벽하게 판별하지 못합니다.
   주황 박스는 외부 또는 발 위치 불확실, 초록 박스는 신뢰 가능한 내부 검출입니다.
5. 내부 1~3명 범주가 3회 연속이면 `사용 중`, 4명 이상 범주가 3회 연속이면 `경기 시작`입니다.
   1→2→3명도 같은 범주이며 확인 횟수가 유지됩니다. 시작/장애 복구도 추가 중복 확인 없이
   3회로 확정합니다. 3↔4명 전환은 양방향 모두 3회가 필요합니다. 내부 0명은 유효 분석이
   **연속 30초** 유지되어야 `사용 가능`이 됩니다. 시작/복구 직후 빈 화면도 30초간 확인합니다.
   분석 간격이 3초를 넘거나 오류가 발생하면 연속 확인을 초기화합니다.
6. 관측 JSON의 `totalPersonCount`는 전체 검출 수, `insidePersonCount`와 호환용 `personCount`는
   가장 최근 유효 분석의 ROI 내부 검출 수입니다. 상태를 바꾸는
   확정 인원수와 일시적으로 다를 수 있습니다. 장애 상태에서는 `null`이며 현황판에
   `확인 불가`로 표시합니다. 0명으로 대체하지 않습니다.

`courtStatus`의 0=사용 가능, 1=예약/호출, 2=사용 중이라는 기존 예약 계약을 유지합니다.
AI 상태는 `courtObservation[index].occupancy`의 `empty`, `occupied`, `playing`으로 구분합니다.
상태와 관측을 한 PATCH로 반영하고, 빈 코트 판정이 기존 호출 예약을 지우지 않도록 서버에서
보호합니다. 2번 코트 이후의 상태와 예약은 전시 모드의 기존 서버 보호를 유지합니다.

서버가 부여한 `lastSeen`이 6초 이상 오래되면 조회 응답에서 `AI 확인 불가`로 표시하고
현재 API는 이 경고만으로 예약/자동 호출을 차단하지 않고 저장된 코트 상태와 대기열 순서를 사용합니다. AI 프로세스가 비정상 종료되어도 비어 있음으로 해석하지 않습니다.
추론과 HTTP 갱신은 작업 스레드에서 실행하며 영상 수신은 최신 프레임 한 장만 보관합니다.
전시 모드에서는 TCP를 끕니다. 기존 추적기는 없으므로 프레임별 YOLO NMS 결과를 집계하며
시간에 걸쳐 검출 수를 누적하지 않습니다. 로그의 `[ROI]`, `[Timing]`, `[Transition]`을 확인합니다.

휴대폰 카메라 앱도 수정됐으므로 기존 설치본만 사용하면 세로 방향과 가이드가 적용되지 않습니다.
`projects/courtnow_camera`에서 `flutter run` 또는 `flutter build apk`로 새 앱을 설치합니다.
새 모델의 실제 촬영 정확도, 세로 회전, 발목 신뢰도는 전시 장비에서 최종 확인해야 합니다.

### 실제 PostgreSQL에 영향 없는 자동 테스트

```powershell
cd E:\CourtNow\projects\courtnow_ai
.\.venv-win\Scripts\python.exe -B -m unittest test_demo_mode test_ai_regression test_exhibition -v
cd E:\CourtNow\projects\courtnow_display
E:\CourtNow\flutter\bin\flutter.bat test --no-pub
cd E:\CourtNow\projects\courtnow_kiosk
E:\CourtNow\flutter\bin\flutter.bat test --no-pub
```

서버 테스트는 매번 새 인메모리 SQLite를 사용하고 실제 DB 접속 정보를 사용하지 않습니다.
따라서 PostgreSQL 고유의 동시 예약/행 잠금과 실제 카메라·브라우저까지 연결한 실기 동작은
이 테스트만으로 검증되지 않습니다. 해당 실기 테스트는 실제 데이터 갱신 범위를 설명하고
별도 승인받은 뒤 진행합니다.
