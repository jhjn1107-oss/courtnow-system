# 업로드 전 검증 기록 (2026-11-15)

- E:/CourtNow 원본에서 작업. 별도 프로젝트 복사본을 만들지 않음.
- 기존 앱 소스 및 비밀 설정은 수정하지 않음. 업로드 제외 규칙 및 복원 문서 추가/보완.
- 업로드 후보에서 현재 .env 비밀값, 서비스계정 개인키, 일반 토큰/개인키 패턴을 검사. 발견 없음.
- 기존 Git 전체 기록도 같은 기준으로 검사. 발견 없음. 이 검사는 모든 종류의 비밀정보 부재를 절대 보장하지는 않음.
- Python 파일 AST 문법 검사 및 Dart 상대 import 참조 검사: 오류 없음.
- 한글 폰트와 라이선스, 앱 간 공통 패키지, 필수 pose 모델 존재 확인.
- Python 기존 테스트 총 101개: 99개 통과, 2개 실패. 독립 실행해도 동일.
- 실패: test_full_integration.FullIntegrationTests.test_every_count_and_fault_recovery_reaches_api,
  test_occlusion.OcclusionAPITests.test_grace_payload_keeps_state_hides_count_and_preserves_reservations.
- 원인: 위 두 검사는 AI 확인 불가 시 예약 차단(409)을 기대하지만 현재 API는 예약/대기 등록 허용(200).
  현재 test_demo_mode 및 키오스크 test는 AI 상태와 무관한 예약 허용을 명시적으로 검증하며 통과.
  업로드 작업에서 기존 예약 동작이나 테스트를 바꾸지 않음. 향후 정책 변경 시 테스트 정합성 정리 필요.
- Flutter: 사용자 앱 1개, 카메라 6개, 현황판 30개, 키오스크 18개 통과(총 55개), 총 4개 건너뜀.
- 실제 PostgreSQL/예약, 카메라, 운영 시작/중지 버튼은 실행하지 않음.
- 새 PC 전체 설치, GPU 및 카메라 실기 확인은 미실시. 새 환경의 자동 실행을 보장하지 않음.

개인정보가 들어갈 수 있는 예전 Colab 실험 노트북, 진단 기준값, 스크린샷과 캐시는 최신 업로드에서 제외.
기존 로컬 파일은 삭제하지 않음. 기존 Git 기록은 재작성하지 않음.
