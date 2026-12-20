Dune Legacy KR v2.4 - ARM64 휴대기기 시험판
R36S(ArkOS), Trimui Smart Pro(PortMaster 지원 펌웨어)

설치:
1. 압축 안의 ports 폴더에 있는 실행 스크립트와 dunelegacykr 폴더를
   해당 기기의 기존 PortMaster 게임 설치 위치에 복사한다.
2. 기존 Windows용 개인판의 원본 PAK 파일을 dunelegacykr 폴더에 복사한다.
   Windows 실행 파일(.exe)은 필요 없다. 엔진용 PAK 3개는 별도 제공한다.
3. 에뮬레이션스테이션/Ports(또는 Trimui의 PortMaster 런처)에서 Dune Legacy KR 실행.
4. 기기 판별이 잘못되면 dunelegacykr/platform.txt를 만들고 R36S 또는 TSP를 한 줄 입력.
   기종 전환 설정은 최초 실행에 적용되므로 이미 설정이 생성되었다면 config/dunelegacy의
   Dune Legacy.ini를 백업한 후 삭제하고 재실행한다.
5. 실행 실패 시 dunelegacykr/launch.log를 확인하고 보내준다.
   Trimui에서 화면 초기화 실패 시 빈 use-system-sdl.txt 파일을 만들어 재시도할 수 있다.
   이 옵션은 기기 내 SDL2가 필요한 심볼을 모두 지원할 때만 작동한다.

입력 (GPTOKEYB / GPTOKEYB2):
왼쪽 스틱: 마우스 이동
A: 왼쪽 클릭, B: 오른쪽 클릭
십자키 또는 오른쪽 스틱: 방향키
START: Enter, SELECT: Esc
L1: Ctrl, R1: Shift, L2: 숫자 1, R2: 숫자 2
X: Space, Y: S 
L3/R3: 마우스 클릭
치트 문자열 입력 등은 USB 키보드가 필요할 수 있음.
각 기기의 버튼 위치 및 커서 이동, 종료 단축키는 실제 기기에서 테스트 필요.

초기 오프닝은 첫 기동 안정성 확인을 위해 기본적으로 비활성화.
한국어, 폰트, 기존 v2.4 소스 수정은 유지.
게임 데이터 PAK 중 원본 상용 데이터는 포함하지 않음.
