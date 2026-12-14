# Demo Core Flow — Verification Record

## 전체 로컬 검증

```bash
bash scripts/start-local.sh --test --open
```

이 명령은 Java 21로 API를 빌드하고 Gradle 테스트를 실행한 뒤, 잠금 파일 기준으로 웹 의존성을 설치하고 Next.js를 빌드합니다. PostgreSQL·Redis·Prometheus·Grafana, API와 웹을 기동하고 OpenAPI, 데모 API, Chrome E2E를 검증합니다. 실행 환경과 옵션은 [README](../../README.md#전체-로컬-스택-한-번에-실행)를 참고하세요.

| 확인 범위 | 검증 항목 |
|----------|-----------|
| API · PostgreSQL | Dev Login, 권한, 프로젝트, 카탈로그, Wizard 완료, 서비스 저장, 환경·태그·알림·Incident·감사 로그 |
| Chrome | 로그인, 프로젝트 생성, 서비스 상세에서 로그 조회, 대시보드·감사·설정·운영 화면 |
| Observability | API `/actuator/health`, Prometheus `nimbus-api` 수집 대상, Grafana `/api/health` |

로컬 데모에서는 GitHub 저장소 생성과 Kubernetes·Argo 배포를 시뮬레이션합니다. 전체 로컬 스택은 웹 `3300`, API `8380`, Prometheus `19091`, Grafana `13002` 포트를 사용하며 터미널과 `tmp/nimbus-local/`에서 결과를 확인할 수 있습니다.

---

## 기존 H2 데모 검증 기록

**Date:** 2026-07-30  
**Scope:** 면접 시연 핵심 경로 (API automated + screenshots)

---

## 1. Automated: `scripts/verify-demo-flow.sh`

**Prerequisite:** API on `:8080` with `spring.profiles.active=local`

```bash
bash scripts/verify-demo-flow.sh
```

### Result: **PASS** (2026-07-30)

| Step | Assertion | Status |
|------|-----------|:------:|
| health | `GET /api/v1/health` → UP | ✅ |
| openapi | `GET /v3/api-docs` | ✅ |
| login | Dev Login → JWT + workspaceId | ✅ |
| me / permissions / dashboard | canMutate · WORKSPACE_MUTATE · openIncidents | ✅ |
| project | `POST /projects` | ✅ |
| catalog | list + detail (`blueprint`) | ✅ |
| wizard provision | create → patch → preview → execute → **COMPLETED** + serviceId | ✅ |
| environments | DEV env present | ✅ |
| tags | PUT tags `demo,verify` · filter `?tag=demo` | ✅ |
| argo | sync mode SIMULATED or LIVE · Application manifest | ✅ |
| notifications | `POST /notifications/sync` scanned | ✅ |
| incidents | `POST /incidents/scan` scanned | ✅ |
| audit | recent mutation items ≥ 1 | ✅ |

**Sample IDs from successful run:**

```text
workspace=1320f543-31a3-4eec-8e78-9f6a86629fbf
project=0457bffe-dd1a-4f66-81c2-2c0432b4a27a
service=2bff174c-0a8d-47c7-a5ac-bb97b25584f7
wizard=4230b63c-5021-40c1-951c-7bef902a7ee8
```

### Local H2 note

File DB: `apps/api/build/data/nimbus.mv.db`  
`ddl-auto=update` 는 예전 ENUM CHECK 를 넓히지 못하는 경우가 있다.  
새 `AuditAction` 추가 후 `UPDATE_SERVICE_TAGS` 등이 500 이면:

```bash
# API 중지 후
rm -f apps/api/build/data/nimbus.mv.db apps/api/build/data/nimbus.trace.db
# bootRun 재기동 후 verify 재실행
```

Entity 측: `AuditLog.action` 은 `varchar(48)` columnDefinition 으로 고정.

---

## 2. Screenshots

| File | Captured |
|------|:--------:|
| `docs/demo/screenshots/01-login.png` … `11-settings.png` | ✅ 11장 |
| Index | [screenshots/README.md](screenshots/README.md) |

재생성:

```bash
# API + Web 기동 후
node scripts/capture-demo-screenshots.mjs
```

---

## 3. Related checks (recommended before interview)

```bash
cd apps/api && ./gradlew test
bash scripts/check-openapi-sync.sh
cd apps/web && npm run test:e2e   # API :8080 required
```

| Check | Notes |
|-------|-------|
| Gradle tests | Auth / Wizard / Audit / Tags / Argo / Notification 등 |
| OpenAPI sync | `docs/api/openapi.yaml` vs runtime |
| Playwright | `platform-smoke` · `ops-features` |

---

## 4. Manual demo checklist (from DEMO-SCENARIO §6)

- [x] API health UP  
- [x] Dev Login → Dashboard (screenshot)  
- [x] Project create (API verify)  
- [x] Wizard COMPLETED (API verify)  
- [x] Environments + Tags + Argo (API verify)  
- [x] Audit mutations (API verify)  
- [x] Notifications / Incidents scan (API verify)  
- [ ] (면접 당일) UI 클릭 1회 dry-run 권장  

---

## 5. Fixed demo path

시연 순서·멘트: **[DEMO-SCENARIO.md](DEMO-SCENARIO.md)** (8~12분 고정)
