# CourtNow — 설치 및 복원 안내

이 저장소는 실행에 필요한 소스, 플랫폼 빌드 설정, 한글 폰트와 AI 모델을 보관합니다.
다운로드만으로 실행되는 완제품이 아닙니다. 아래 개발 도구 설치, 의존성 설치, 새 DB 및 비밀 설정이 필요합니다.
실제 DB의 체육관/예약 기록, 비밀번호, 인증키, 설치된 프로그램은 포함하지 않습니다.

## 구성

| 경로 | 용도 |
|---|---|
| projects/courtnow | 사용자/관리 앱 |
| projects/courtnow_ai | FastAPI API, PostgreSQL 연결, AI 분석, 실행/중지 도구 |
| projects/courtnow_camera | 휴대폰/태블릿 카메라 전송 앱 |
| projects/courtnow_display | 현황판 |
| projects/courtnow_kiosk | 예약 키오스크 |
| projects/courtnow_shared | 공통 API 클라이언트 및 한글 폰트(OFL.txt 포함) |

테스트는 실행 동작을 검증하는 자료이므로 함께 보관합니다. SDK, 가상환경, 빌드 결과, 캐시,
인증키, 로컬 DB 및 진단 기록, 예전 Colab 실험 노트북은 제외합니다.
`yolov8n-pose.pt`는 현재 실행 감독 프로그램의 필수 파일입니다.
`yolov8n.pt`는 기존 분석 도구 호환용으로 유지합니다.

## 1. Windows 개발 도구 준비

기존 폴더를 덮어쓰지 말고 새 위치로 내려받습니다. 폴더 구조는 유지하십시오.
현재 PC에서 확인한 환경: Python 3.13.14, Flutter 3.47.4(Dart 3.13.3), PostgreSQL 18.
Chrome, Git, Android SDK platform-tools(ADB)가 필요합니다. 카메라 APK 빌드에는 Android SDK/JDK도 필요합니다.
Flutter SDK는 저장소 루트의 `flutter` 폴더에 설치하십시오. 실행/준비 스크립트가
`flutter\bin\flutter.bat` 경로를 사용합니다. SDK 자체는 GitHub에 올리지 않습니다.

## 2. Python 의존성과 비밀 설정

저장소 루트에서 PowerShell을 열어 실행합니다.

```powershell
py -3.13 -m venv projects/courtnow_ai/.venv-win
& ./projects/courtnow_ai/.venv-win/Scripts/python.exe -m pip install -r ./projects/courtnow_ai/requirements.txt -c ./projects/courtnow_ai/constraints-tested.txt
Copy-Item ./projects/courtnow_ai/.env.example ./projects/courtnow_ai/.env
```

이미 `.env`가 있으면 덮어쓰지 마십시오. 새 `.env`의 DATABASE_URL에 새 로컬 PostgreSQL DB 접속 정보를 넣고,
ADMIN_PASSWORD, TOKEN_SECRET, INTERNAL_API_KEY를 각기 새롭고 충분히 긴 값으로 설정하십시오.
예제 값 그대로 운영하지 마십시오. DB 역할과 빈 데이터베이스 `courtnow`는 PostgreSQL 관리 도구에서 먼저 만듭니다.
이 비밀번호/키는 GitHub가 아닌 별도의 안전한 곳에 보관해야 합니다.
AI와 API가 같은 `.env`를 사용하므로 INTERNAL_API_KEY가 일치해야 합니다.

현재 GPU 환경은 torch 2.7.1+cu118입니다. GPU 드라이버와 CUDA에 맞는 PyTorch 설치는 별도로 필요할 수 있습니다.
기본 의존성 설치가 이 GPU 구성을 재현한다고 보장하지 않습니다. AI 코드는 CPU 대체 실행도 지원합니다.

## 3. 새 DB를 처음 만들 때만 초기화

기본 예제는 전시 모드(COURTNOW_DEMO_MODE=1)라서 테이블/체육관을 자동 생성하지 않습니다.
**새로 만든 빈 DB에만** 아래 명령으로 일반 모드를 잠시 실행하십시오.
기존 운영 DB에 실행하면 상태/예약 만료 처리 등이 발생할 수 있습니다.

```powershell
Set-Location ./projects/courtnow_ai
$env:COURTNOW_DEMO_MODE='0'
& ./.venv-win/Scripts/python.exe -B -m uvicorn api_server:app --host 127.0.0.1 --port 8000
```

서버 기동 후 Ctrl+C로 중지하고 `Remove-Item Env:COURTNOW_DEMO_MODE`로 임시 환경변수를 해제합니다.
새 DB에는 기본 CourtNow 체육관과 6개 코트가 생성됩니다. 과거 예약/체육관 데이터를 복원하려면
별도의 PostgreSQL 백업이 필요합니다. 이 저장소에는 실제 데이터가 없습니다.

## 4. 앱 의존성과 빌드 준비

저장소 루트로 돌아가 각 앱의 의존성을 준비합니다.

```powershell
foreach ($app in 'courtnow','courtnow_camera','courtnow_display','courtnow_kiosk') {
  Push-Location "./projects/$app"
  try { & ../../flutter/bin/flutter.bat pub get } finally { Pop-Location }
}
& ./projects/courtnow_ai/Prepare-Exhibition.ps1
```

준비 스크립트는 현황판/키오스크 오프라인 웹과 카메라 APK를 빌드합니다.
카메라 APK는 `projects/courtnow_camera/build/app/outputs/flutter-apk/app-release.apk`입니다.
휴대기기에 설치하고 카메라 권한/USB 디버깅을 승인하십시오.
사용자 앱은 `projects/courtnow`에서 Flutter로 실행하며 `--dart-define=COURTNOW_API_URL=http://접속가능한서버주소:8000`을 전달합니다.
휴대기기의 127.0.0.1은 노트북 주소가 아닙니다. 외부 기기는 접속 가능한 서버 주소를 사용해야 합니다.

## 5. 실행

PostgreSQL 서비스 이름 `postgresql-x64-18`과 Chrome 설치를 확인한 뒤 루트의 `Start-CourtNow.cmd`를 실행합니다.
이 시작 버튼은 새 웹 세션을 열 때 **기존 활성 예약을 취소하고 코트 상태를 초기화**합니다.
예약을 유지해야 한다면 시작 버튼을 누르지 말고 `LOCAL_STACK.md`의 개별 실행 절차를 사용하십시오.
현황판은 http://127.0.0.1:8081, 키오스크는 http://127.0.0.1:8082 입니다.
API/AI/웹 포트는 각각 8000/8765/8081/8082입니다. 중복 실행하지 마십시오.
중지는 `Stop-CourtNow.cmd`입니다. USB 카메라는 한 대만 연결하십시오.
방화벽/공유기/기기 연결은 장비마다 추가 설정이 필요할 수 있습니다.

## 검증과 제한

실제 DB 및 카메라를 사용하지 않는 Python 검증:

```powershell
Set-Location ./projects/courtnow_ai
& ./.venv-win/Scripts/python.exe -B -m unittest test_demo_mode test_ai_regression test_exhibition test_full_integration test_occlusion test_usb_camera -v
```

`test_database.py`처럼 실제 접속을 하는 파일을 포함한 일괄 테스트 탐색은 피하십시오.
상세 운영 설명은 `projects/courtnow_ai/LOCAL_STACK.md`를 보십시오.
다른 PC에서 전체 설치/실기 동작은 별도 확인이 필요하며, DB 백업/비밀정보 없이 기존 운영 상태가 자동 복원되지는 않습니다.

검증 결과 및 기존 테스트의 알려진 불일치는 `VERIFICATION.md`를 참고하십시오.
