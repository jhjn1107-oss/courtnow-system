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
