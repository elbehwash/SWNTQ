# SWNTQ

Payments platform for Egypt: a customer wallet app, a merchant POS app, and a backend that moves money through Egypt Post.

Technical design: https://claude.ai/artifact/JkfDaBRotSEK9b6jK49M6B

## What is in this repository

| Folder | What it is |
| --- | --- |
| `backend/` | Kotlin + Spring Boot 4 API on PostgreSQL: ledger, sign-in, wallet, QR payments, settlement, Egypt Post adapter |
| `apps/customer/` | Flutter app (Android + iOS): sign up, top up, scan and pay, history. Arabic and English |
| `apps/merchant/` | Flutter POS app (Android + iOS): register a business, charge by QR, live payment alerts, sales, shop QR |
| `packages/swntq_core/` | Shared Flutter code: API client, device signing key, sign-in and PIN screens, strings, theme |
| `infra/` | Docker Compose for local development |
| `.github/workflows/` | CI: backend tests on PostgreSQL, Flutter analyze and tests |
| `swntq test cases.docx` | Test-case matrix (48 cases in 7 areas) |

## Run it locally

Backend (needs Java 21 and PostgreSQL 16, or Docker):

```bash
cd infra && docker compose up -d postgres          # or use your own PostgreSQL with a database named swntq
cd ../backend && SPRING_PROFILES_ACTIVE=dev DB_PASSWORD=postgres ./gradlew bootRun
curl localhost:8080/actuator/health                 # {"status":"UP"}
```

The `dev` profile uses the mock Egypt Post and shows the SMS code in the app, so no SMS provider is needed.

Apps (needs Flutter 3.50+ and an Android emulator or a phone):

```bash
cd apps/customer && flutter run      # the emulator reaches your computer at 10.0.2.2:8080
cd apps/merchant && flutter run
# a real phone or a server: flutter run --dart-define=API_BASE_URL=https://your-server
```

Try the full loop: sign up in the merchant app, register a business, type an amount and press Charge. Sign up in the customer app, top up, tap Scan & pay and scan the QR (on an emulator, use the keyboard icon to paste the code). The merchant screen turns green when the payment lands.

## Tests

```bash
cd backend && ./gradlew test                                  # needs a database named swntq_test
cd packages/swntq_core && flutter test
LIVE_API=http://localhost:8080 flutter test test/live_api_test.dart   # Dart client against a running backend
cd apps/customer && flutter test; cd ../merchant && flutter test
```

## Egypt Post

All calls go through `EgyptPostGateway` (`backend/src/main/kotlin/com/swntq/rails`). The mock runs by default (`EGYPT_POST_MODE=mock`). When Egypt Post shares its API, implement `LiveEgyptPostGateway` and switch to `EGYPT_POST_MODE=live`.

The mock has fixed test amounts:

| Amount | Result |
| --- | --- |
| EGP 13.13 | Top-up or payout declined |
| EGP 99.99 | Egypt Post does not answer (timeout); the top-up stays pending |
| National ID starting with 000 | KYC fails |

## Placeholders to replace before the pilot

- Merchant fee 1.5% and Egypt Post's 50% share of fees: set from the signed agreement.
- Wallet limits per KYC tier (`swntq.limits`): must match the CBE limits Egypt Post applies.
- SMS sender (`LoggingSmsSender`): connect an Egyptian SMS gateway.
- Device key: move key generation into the phone's secure hardware (StrongBox / Secure Enclave).
- Live merchant events are per server; add Redis pub/sub when running more than one backend node.
- Secrets (`JWT_SECRET`, database password) come from Vault in production, never from the repository.

## Security rules in the code

- Money is whole piastres in `BIGINT`, never floating point.
- Every money movement is one balanced, append-only ledger entry; the database refuses edits and deletes.
- Payments and top-ups carry an `Idempotency-Key` and are signed by a key held on the phone.
- PIN is hashed with Argon2 and locks for 30 minutes after 5 wrong tries.
- Nightly settlement reconciles payouts, top-ups and the float against Egypt Post's file.
