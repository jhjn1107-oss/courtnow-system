"""
CourtNow TCP/UDP 중계 서버

구조: detect.py → TCP(9000) → 이 서버 → UDP 브로드캐스트(9001) → Flutter 클라이언트들

실행 순서:
  1. python tcp_udp_server.py   ← 먼저 실행
  2. python detect.py

필요 패키지: 표준 라이브러리만 사용
"""

import socket
import threading
import json
import errno

TCP_PORT = 9000
UDP_PORT = 9001

_udp_sock: socket.socket | None = None


def _create_udp_sock() -> socket.socket:
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    return sock


def handle_client(conn: socket.socket, addr) -> None:
    print(f"[TCP] detect.py 연결됨: {addr}")
    try:
        while True:
            # 4바이트 헤더로 메시지 길이 수신
            header = b''
            while len(header) < 4:
                chunk = conn.recv(4 - len(header))
                if not chunk:
                    print(f"[TCP] 연결 종료: {addr} — detect.py가 정상 종료됨")
                    return
                header += chunk
            length = int.from_bytes(header, 'big')

            # 본문 수신
            data = b''
            while len(data) < length:
                chunk = conn.recv(length - len(data))
                if not chunk:
                    return
                data += chunk

            # UDP 브로드캐스트
            _udp_sock.sendto(data, ('255.255.255.255', UDP_PORT))

            try:
                payload = json.loads(data)
                print(f"[브로드캐스트] gym={payload.get('gym_id', '?')} "
                      f"상태={payload.get('court_states')}")
            except json.JSONDecodeError as e:
                print(f"[오류] JSON 파싱 실패: {e}")

    except ConnectionResetError:
        print(f"[오류 {errno.ECONNRESET}] {addr} 연결이 강제 종료됨 — detect.py가 비정상 종료됨")
    except BrokenPipeError:
        print(f"[오류 {errno.EPIPE}] {addr} 파이프 끊김 — 데이터 전송 중 연결 단절")
    except OSError as e:
        print(f"[오류 {e.errno}] 소켓 오류: {e.strerror}")
    finally:
        conn.close()
        print(f"[TCP] {addr} 소켓 닫힘")


def main() -> None:
    global _udp_sock

    # UDP 소켓 생성
    try:
        _udp_sock = _create_udp_sock()
    except OSError as e:
        print(f"[오류 {e.errno}] UDP 소켓 생성 실패: {e.strerror}")
        return

    # TCP 서버 소켓 생성
    try:
        server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        server.bind(('', TCP_PORT))
        server.listen(5)
    except OSError as e:
        if e.errno == errno.EADDRINUSE:
            print(f"[오류 {e.errno}] 포트 {TCP_PORT}이 이미 사용 중입니다. 기존 서버를 종료 후 재실행하세요.")
        else:
            print(f"[오류 {e.errno}] 서버 소켓 생성 실패: {e.strerror}")
        return

    try:
        local_ip = socket.gethostbyname(socket.gethostname())
    except OSError:
        local_ip = '127.0.0.1'

    print('=' * 50)
    print('  CourtNow TCP/UDP 중계 서버')
    print('=' * 50)
    print(f'  서버 IP        : {local_ip}')
    print(f'  TCP 수신 포트   : {TCP_PORT}  ← detect.py')
    print(f'  UDP 브로드캐스트 : {UDP_PORT}  → Flutter 클라이언트')
    print('  종료: Ctrl+C')
    print('=' * 50)

    try:
        while True:
            conn, addr = server.accept()
            t = threading.Thread(target=handle_client, args=(conn, addr))
            t.daemon = True
            t.start()
    except KeyboardInterrupt:
        print("\n[종료] 사용자가 서버를 종료했습니다.")
    except OSError as e:
        print(f"[오류 {e.errno}] accept 실패: {e.strerror}")
    finally:
        server.close()
        _udp_sock.close()


if __name__ == '__main__':
    main()
