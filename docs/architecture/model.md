# 아키텍처 데이터 모델

[공개 인벤토리](../../infrastructure.yaml)에서 자원과 배치 관계를 관리하고, [시스템 목록](systems.json)에는 시스템 ID, 표시명, 상태, 공개 여부와 인벤토리 참조를 기록

| 홈 서버 필드 | 의미 |
|---|---|
| `hosted_on` | 해당 구성요소를 호스팅하는 자원 |
| `network_ref` | 자원이 속한 네트워크 |
| `basis: design` | PPTX에 기록된 배치 설계 |

## 서비스 모델

| 구분 | 위치 | 기준 |
|---|---|---|
| Service | `services/{서비스}.json`의 `service` | 서비스 ID, 도메인, 설명과 응답 상태. `responding`, `unavailable`은 관측 근거와 함께 사용하고 실행 여부가 미확인이면 `unknown`을 사용 |
| System | `systems.json` | 클라우드·온프레미스 자원의 공통 참조. `inventory_ref`는 인벤토리의 `infrastructure` 아래 점 경로. 공급자·자원 종류는 참조 대상에서 확인 |
| Component | `components` | 서비스에서 사용하는 앱, 컨테이너, DB 또는 호출 대상. 외부 함수·도메인은 서비스 경계에서만 기술 |
| Relationship | `relationships` | `from`, `to`에 전역 ID를 사용. 호출 종류, 요청과 응답을 기록. 브라우저는 `actor.browser`로 참조 |
| Deployment | `deployments` | 구성요소 유형과 대상 자원 종류를 대조. 배포 근거에 DNS의 컴퓨팅 대상이 있으면 해당 대상과 시스템 참조의 일치 여부 확인. Compose 사용 시 파일과 서비스명을 구성요소의 근거와 대조 |
| Flow | `flows` | 동기 요청 한 경로를 관계 ID의 순서로 기재. 다이어그램은 요청을 순서대로, 응답을 역순으로 생성 |
| Evidence | `evidence` | 인벤토리 경로, 저장소 파일 또는 날짜가 있는 관측 기록. 같은 서비스 안에서 근거 ID로 참조 |

서비스·시스템·구성요소 ID는 배포 자원 이름과 별도로 관리

| 대상 | ID 형식 또는 범위 |
|---|---|
| 서비스 | `service.{서비스}` |
| 시스템 | `system.{자원}` |
| 구성요소 | `component.{서비스}.{역할}` |
| 관계·흐름·근거 | 서비스 파일 안에서만 사용하는 ID |

## 상태 및 공개 범위

- **구성 상태** — 현재 구성은 `as_is`, 계획은 `to_be`로 구분. 설정 파일은 배치 근거로 사용하고, 실제 실행 여부는 관측 기록으로 판단
- **공개 여부** — 현재 구성과 계획 모두 `public`으로 웹사이트 공개 여부를 개별 지정. 공개 관계에서는 공개 대상만 참조
- **근거 종류** — 선언·구현에는 `inventory`와 `repository`, 특정 경로의 응답에는 `public_response`, 직접 관측한 실행·자원 상태에는 `runtime`과 `provider_api` 사용. 관측 날짜와 확인 범위는 `checked_at`과 `result`에 기록
- **서비스 응답** — 웹 응답 코드는 `http_status`에 기록. 서비스 상태는 해당 도메인의 최신 관측일에 기록된 2xx·503 응답 또는 실행 관측의 `observed_status`와 대조. 그 밖의 HTTP 코드는 서비스 전체의 장애 판정에서 제외
- **공개 데이터** — 다이어그램에는 표시명과 요청·응답만 사용. `public: false` 항목도 Git에 저장되므로 내부 주소, 자격 증명, 원본 URL과 보안 정책 상세는 문서와 모델에서 제외

## 서비스 추가

1. `services/`에 서비스 JSON 파일 추가
2. 기존 자원에 배포할 때는 해당 시스템 ID를 참조. 여러 서비스가 같은 자원을 쓰면 같은 시스템 ID 사용
3. 새 자원에 배포할 때만 공개 인벤토리에 자원을 등록하고 `systems.json`에 연결

AWS 또는 Proxmox API로 자원을 수집할 때는 기존 인벤토리와 대조한 뒤 관측 근거를 추가. 계정·호스트 식별자와 전체 API 응답은 공개 모델에서 제외

## 모델 검증

저장소 루트에서 Ruby 표준 라이브러리로 전체 서비스의 ID와 참조, 인벤토리 경로, Compose 서비스명, 상태·공개 범위와 요청 순서를 검증. 검증과 다이어그램 생성에는 공개 인벤토리 사용

```bash
ruby docs/architecture/architecture.rb
```

**외부 저장소 검색**

- 기본 검색 위치는 Infrastructure와 같은 상위 디렉터리와 그 아래 한 단계. 로컬 저장소에서 origin, 고정 커밋과 근거 파일을 확인한 뒤 로컬 근거가 없으면 GitHub에서 조회
- 검색 위치를 직접 지정할 때는 `ARCHITECTURE_REPOSITORIES`에 저장소들의 상위 디렉터리를 입력. 여러 위치는 운영체제의 경로 구분자로 연결. macOS 설정 예시로 `ARCHITECTURE_REPOSITORIES="..:../MeritzSecurities"` 사용
- 로컬 근거만 검증할 때는 `ARCHITECTURE_OFFLINE=1` 사용

| 종료 코드 | 검증 결과 |
|---|---|
| 0 | 검증 통과 |
| 1 | 잘못된 참조·배포·상태 |
| 2 (`NOT VERIFIED`) | 외부 근거 접근 실패 또는 판정 자료 부족. 공개 다이어그램 출력 보류 |

**회귀 테스트**

```bash
ruby docs/architecture/tests/architecture_test.rb
```

## 요청 흐름 다이어그램

서비스 ID와 흐름 ID를 지정해 해당 경로의 Mermaid 원본 출력

```bash
ruby docs/architecture/architecture.rb service.www infrastructure
```

Sport API, 정적 파일, TQQQ의 요청 흐름 생성 예시

```bash
ruby docs/architecture/architecture.rb service.api card
ruby docs/architecture/architecture.rb service.resource cache-miss
ruby docs/architecture/architecture.rb service.tqqq dashboard
ruby docs/architecture/architecture.rb service.tqqq record
```

| PDF 흐름 ID | 요청 경로 |
|---|---|
| `pdf-direct` | 리소스 도메인 직접 조회 |
| `pdf-viewer` | 같은 도메인에서 원본으로 전달 |
| `pdf-local` | 외부 rewrite 미설정 시 같은 도메인에서 처리 |

Mermaid CLI를 사용한 SVG 렌더링

```bash
mmdc -i docs/architecture/diagrams/www-infrastructure.mmd -o /tmp/www-infrastructure.svg
```
