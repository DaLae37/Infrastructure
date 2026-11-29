# Infrastructure

`dalae37.com`의 인프라 저장소

### `infrastructure.yaml`

공개용 자원 종류, 역할과 서비스 간 연결을 기재

네트워크 대역, 서브넷, 호스트 설정을 포함한 운영 인벤토리는 로컬 `infrastructure.private.yaml`에서 관리한다. 해당 파일은 Git에서 제외하며 공개 문서 검증에는 `infrastructure.yaml`을 사용한다.

#### Naming Convention

인프라 자원은 아래 규칙을 사용

```text
{environment}-{provider}-{location}-{role}{index}
ex : dev-local-lab-app01
```

호스트 네임은 아래 규칙을 사용

```text
{role}{index}
ex : web01
```

### `docker/`

Docker 관련 이미지 및 구성 정보 디렉터리

### `docs/architecture/`

[서비스 구성과 배포 자원](docs/architecture/README.md)을 관리하는 디렉터리

## License

[The Unlicense](LICENSE)
