# Architecture

`dalae37.com`의 서비스 구성, 요청 흐름과 배포 자원을 관리

## www.dalae37.com

[서비스 정의](services/www.json) · [시스템 목록](systems.json) · [요청 흐름 다이어그램](diagrams/www-infrastructure.mmd)

| 대상 | 구성 | 확인 범위 |
|---|---|---|
| 인프라 페이지 | 브라우저 → Cloudflare Edge → 웹 Nginx → Next.js. Next.js가 반환한 페이지 HTML을 역순으로 전달 | 2026-11-23 공개 경로에서 HTTP 200과 인프라 페이지 본문 확인. 다이어그램은 원본으로 전달되는 GET 요청 기준 |
| 웹 배포 | 인벤토리의 웹 EC2 한 대에 Nginx와 Next.js 컨테이너를 연결 | 프록시 DNS 레코드의 대상과 도메인별 Compose 기준. 호스트의 실행 상태와 이미지 버전은 미확인 |
| 홈 팀 카드 | Next.js 서버가 팀별 Lambda Function URL에 서명한 GET 요청을 보내고 카드 HTML을 홈에 표시. 조회 실패 시 해당 팀의 대체 표시를 사용 | 홈 컴포넌트와 호출 코드 기준. 인벤토리의 개별 Lambda와 대응 관계는 미확인 |
| 이미지·PDF 새 창 | `RESOURCE_URL` 설정 시 브라우저가 리소스 도메인에 직접 요청. 미설정 시 같은 도메인의 `/resource/...` 사용 | 홈 로고와 프로필의 ‘새 창에서 보기’ URL 생성 코드 기준 |
| PDF 내장 뷰어·다운로드 | 항상 같은 도메인의 `/resource/...`를 요청. Next.js 빌드 설정에 원본 URL이 있으면 접두사를 제거한 경로로 rewrite | `next.config.ts`의 공백·끝 슬래시 제거 후 값이 비면 외부 rewrite 없음. 이 경우 파일 유무와 응답 코드는 미확인 |
| 확장 예정 | Spring 애플리케이션, 웹사이트의 Azure DB 사용 | 기존 인프라 페이지의 확장 계획. 두 구성요소의 배포·통신 관계는 미확인 |

일반 HTTP 요청이 웹 Nginx에 도달하면 HTTPS로 리다이렉트한다. Nginx의 `/healthz`는 자체 응답이며, 일반 HTTPS 페이지는 Next.js에 전달한다. Next.js에 연결할 수 없는 경우를 위한 임시 페이지와 503 응답이 설정되어 있다. 인프라 페이지 조회에는 홈 팀 카드 호출이 포함되지 않는다.

## 데이터 모델

공개 자원은 루트의 `infrastructure.yaml`에서 관리한다. `systems.json`에는 문서에서 사용하는 시스템 ID, 표시명, 상태, 공개 여부와 공개 인벤토리 참조만 기재한다. 운영 인벤토리는 검증과 다이어그램 생성에 사용하지 않는다.

| 구분 | 위치 | 기준 |
|---|---|---|
| Service | `services/{서비스}.json`의 `service` | 서비스 ID, 도메인, 설명과 응답 상태. `responding`, `unavailable`은 관측 근거와 함께 사용하고 실행 여부가 미확인이면 `unknown`을 사용 |
| System | `systems.json` | 클라우드·온프레미스 자원의 공통 참조. `inventory_ref`는 인벤토리의 `infrastructure` 아래 점 경로. 공급자·자원 종류는 참조 대상에서 확인 |
| Component | `components` | 서비스에서 사용하는 앱, 컨테이너, DB 또는 호출 대상. 외부 함수·도메인은 서비스 경계에서만 기술 |
| Relationship | `relationships` | `from`, `to`에 전역 ID를 사용. 호출 종류, 요청과 응답을 기록. 브라우저는 `actor.browser`로 참조 |
| Deployment | `deployments` | 구성요소 유형과 대상 자원 종류를 대조. 배포 근거에 DNS의 컴퓨팅 대상이 있으면 시스템 참조와 일치해야 함. Compose 사용 시 파일과 서비스명을 구성요소의 근거와 대조 |
| Flow | `flows` | 동기 요청 한 경로를 관계 ID의 순서로 기재. 다이어그램은 요청을 순서대로, 응답을 역순으로 생성 |
| Evidence | `evidence` | 인벤토리 경로, 저장소 파일 또는 날짜가 있는 관측 기록. 같은 서비스 안에서 근거 ID로 참조 |

서비스 ID는 `service.{서비스}`, 시스템 ID는 `system.{자원}`, 구성요소 ID는 `component.{서비스}.{역할}` 형식을 사용한다. 이 ID는 배포 자원 이름과 별도로 유지한다. 관계·흐름·근거 ID의 범위는 서비스 파일 하나다.

### 상태 및 공개 범위

- `state`는 현재 구성 `as_is`와 계획 `to_be`로 구분한다. 현재 구성에 기록한 배치도 근거가 설정 파일이면 실행 여부는 미확인이다.
- `public`은 해당 항목을 웹사이트에 표시할 수 있는지 나타낸다. 현재 구성과 계획 모두 공개 여부를 개별 지정한다. 공개 관계는 공개 대상만 참조한다.
- `inventory`와 `repository`는 선언·구현 근거다. `public_response`는 특정 경로의 응답, `runtime`과 `provider_api`는 직접 관측한 실행·자원 상태에 사용한다. 관측에는 `checked_at`과 `result`로 날짜와 확인 범위를 기록한다.
- 웹 응답에는 `http_status`를 기록한다. 서비스 응답 상태는 해당 도메인에서 관측한 최신 날짜의 2xx 또는 503, 실행 관측의 명시적 `observed_status`와 대조한다. 다른 HTTP 코드는 서비스 전체의 장애 여부를 결정하는 근거로 사용하지 않는다.
- 공개 다이어그램에는 표시명과 요청·응답만 사용한다. `public: false`도 Git에 저장되므로 내부 주소, 자격 증명, 원본 URL과 보안 정책 상세는 이 디렉터리에 기재하지 않는다.

### 서비스 추가

`services/`에 JSON 파일을 추가하고 기존 시스템 ID를 참조한다. 새 자원이 있을 때만 인벤토리와 `systems.json`을 연결한다. 여러 서비스가 같은 시스템을 사용할 경우 각 서비스의 배포 항목에 같은 시스템 ID를 사용한다.

AWS 또는 Proxmox API로 자원을 수집하는 경우 기존 인벤토리 자원과 대조하고 관측 근거를 추가한다. 수집 결과의 계정·호스트 식별자와 전체 API 응답은 공개 모델에 복사하지 않는다.

### 확인

저장소 루트에서 Ruby 표준 라이브러리로 전체 서비스의 ID와 참조, 인벤토리 경로, Compose 서비스명, 상태·공개 범위와 흐름 순서를 확인한다.

```bash
ruby docs/architecture/architecture.rb
```

고정 커밋의 외부 파일은 같은 상위 디렉터리에 있는 Git 저장소의 origin, 커밋과 파일을 확인한다. 다른 위치는 `ARCHITECTURE_REPOSITORIES`에 저장소들의 상위 디렉터리를 지정한다. 로컬 근거가 없으면 GitHub에 조회한다. `ARCHITECTURE_OFFLINE=1`로 로컬 검증만 실행할 수 있다.

정상 검증은 종료 코드 0, 잘못된 참조·배포·상태는 1, 외부 근거 접근 실패 또는 판정 자료 부족은 2(`NOT VERIFIED`)다. 확인할 수 없는 근거가 있으면 공개 다이어그램을 출력하지 않는다.

```bash
ruby docs/architecture/tests/architecture_test.rb
```

공개 흐름의 Mermaid 원본을 표준 출력으로 확인한다.

```bash
ruby docs/architecture/architecture.rb service.www infrastructure
```

PDF 경로는 `pdf-direct`, `pdf-viewer`, `pdf-local`을 흐름 ID로 사용한다. 각각 리소스 도메인 직접 조회, 같은 도메인에서 원본으로 전달, 외부 rewrite 미설정 시의 경로를 표시한다.

Mermaid CLI를 사용하는 경우 SVG로 렌더링한다.

```bash
mmdc -i docs/architecture/diagrams/www-infrastructure.mmd -o /tmp/www-infrastructure.svg
```
