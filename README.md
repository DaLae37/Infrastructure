# Infrastructure

`dalae37.com`의 홈 서버와 클라우드 자원, 서비스별 배포 구성을 관리하는 저장소

| 내용 | 문서 |
|---|---|
| 홈 서버 구성과 서비스별 요청 경로 | [인프라 아키텍처](docs/architecture/README.md) |
| 공급자별 자원과 네트워크 연결 | [공개 인벤토리](infrastructure.yaml) |
| 웹사이트와 Sport API의 컨테이너 배치 | [웹사이트 Compose](docker/www.dalae37.com/compose.yaml) · [API Compose](docker/api.dalae37.com/compose.yaml) |
| HTTPS 인증서 발급과 자동 갱신 | [Let's Encrypt 운영 안내](docker/letsencrypt/README.md) |

## 인프라 자료

- **전체 설계** — `인프라구조.pptx`에서 홈 서버와 클라우드의 배치 구성 관리
- **공개 인벤토리** — 자원 종류, 역할과 연결 관계 기록
- **로컬 운영 인벤토리** — 내부 네트워크 대역과 호스트 설정 관리

## 자원 이름

| 대상 | 형식 | 예시 |
|---|---|---|
| 인프라 자원 | `{environment}-{provider}-{location}-{role}{index}` | `dev-local-lab-app01` |
| 호스트 | `{role}{index}` | `web01` |

## License

[The Unlicense](LICENSE)
