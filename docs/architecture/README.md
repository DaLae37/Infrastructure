# 인프라 아키텍처

`인프라구조.pptx`와 저장소 설정을 기준으로 정리한 홈 서버 배치와 클라우드 서비스별 요청 경로

## 홈 서버 자원

- **홈 LAN** — 라우터, 통합 서버, 개발용 Mac mini 연결
- **통합 서버** — Proxmox 호스트 한 대에 가상 머신 두 대를 배치하는 설계

| 가상 머신 | 역할 |
|---|---|
| Ubuntu VM | Docker에서 사진 서비스 Immich 실행 |
| TrueNAS VM | NAS 스토리지 제공 |

## 서비스별 요청 경로

| 서비스 | 요청 경로 | 역할 |
|---|---|---|
| [www.dalae37.com](services/www.json) | Cloudflare → AWS EC2의 Nginx → Next.js | 프로필, 프로젝트와 인프라 페이지 제공 |
| [api.dalae37.com](services/api.json) | Cloudflare → Google Compute Engine의 Nginx → Sport API | 팀별 순위와 다음 경기를 JSON으로 반환 |
| [resource.dalae37.com](services/resource.json) | Cloudflare → CloudFront → 캐시에 없으면 S3 | 이미지와 PDF 배포 |
| [tqqq.dalae37.com](services/tqqq.json) | Cloudflare Tunnel → cloudflared → 대시보드 → 엔진 읽기 API | 보유 현황과 거래 이력 조회 |

### www.dalae37.com

웹 Nginx와 Next.js를 같은 EC2에 배치. [인프라 페이지 요청 흐름](diagrams/www-infrastructure.mmd)

| 요청 | Nginx 동작 |
|---|---|
| HTTP 요청 | HTTPS로 리다이렉트 |
| 일반 페이지 | Next.js에 전달. 연결 실패 시 임시 페이지와 함께 503 반환 |
| `/healthz` | Nginx에서 직접 응답 |

- **홈 팀 카드** — Next.js가 서명된 요청으로 팀별 Lambda에서 카드 HTML을 조회. 조회에 실패한 팀의 카드에는 대체 내용 표시
- **홈 로고와 새 창으로 여는 PDF** — `RESOURCE_URL` 설정 시 브라우저가 리소스 도메인에 직접 요청. 미설정 시 웹사이트의 `/resource/...` 경로 사용
- **내장 PDF 뷰어와 다운로드** — 항상 웹사이트의 `/resource/...` 경로로 요청. 빌드 시 `RESOURCE_URL`이 있으면 Next.js가 `/resource` 접두사를 제거한 경로로 원본에 요청하고, 값이 비어 있으면 같은 도메인에서 처리

### Sport API와 정적 파일

**Sport API**는 홈 팀 카드 Lambda가 호출하는 경기 정보 API. `/sport` 응답은 팀별로 기본 10분간 메모리에 보관. 캐시에 없으면 삼성 라이온즈는 KBO에서, FC서울은 K League에서 조회

**정적 파일**은 CloudFront 캐시에서 반환. 캐시에 없는 파일만 서울 리전의 S3 원본 저장소에서 조회

### TQQQ

- **대시보드** — cloudflared와 같은 ECS Fargate 태스크에 배치. 거래 내역은 대시보드가 엔진 읽기 API에서 조회하고, 차트는 브라우저가 TradingView에서 직접 조회
- **자동매매 엔진** — 별도 Fargate 태스크에서 워커를 주기적으로 실행하는 구성. 주문 조건 충족 시 메리츠증권 Open API를 호출하고, 주문 이벤트와 체결 상태를 RDS PostgreSQL에 기록

## 구축 예정

| 서비스 | 예정된 변경 |
|---|---|
| 웹사이트 | Spring 애플리케이션 추가, Azure SQL Database 연동 |
| TQQQ | 엔진은 EC2의 Docker로, 데이터베이스는 홈 서버 PostgreSQL로 이전 |

## 관련 문서

- [공급자별 자원 목록](../../infrastructure.yaml)
- [서비스 추가와 요청 흐름 다이어그램 생성 방법](model.md)
