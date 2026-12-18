# Salesforce REST Integration Patterns

Inbound Apex REST API and outbound callouts with retry and logging: the two integration patterns that come up in almost every Salesforce project.

> **Portfolio project.** Written from scratch to demonstrate integration patterns. It contains no employer or client code, endpoints, credentials, or data. All sample data is synthetic.

## Business problem

Account data has to stay in step between Salesforce and an external ERP. The ERP needs to create and read Accounts in Salesforce, and Salesforce needs to push changes back. Transient failures (timeouts, 503s) must not lose updates, and support teams need a record of every call.

## What it does

**Inbound: `AccountRestResource`** (`/services/apexrest/v1/accounts`)

| Method | Path | Result |
| --- | --- | --- |
| GET | `/v1/accounts/{externalId}` | `200` with the Account, `404` if not found, `400` if no id |
| POST | `/v1/accounts` | Upsert on `External_Id__c`: `201` created, `200` updated, `400` invalid, `422` DML failure |

Example:

```bash
curl -X POST "$INSTANCE_URL/services/apexrest/v1/accounts" \
  -H "Authorization: Bearer $ACCESS_TOKEN" -H "Content-Type: application/json" \
  -d '{"externalId":"ERP-1001","name":"Acme Test Co","billingState":"GA"}'
```

```json
{ "success": true, "salesforceId": "001...", "errors": [] }
```

**Outbound: `AccountSyncJob`** (Queueable, `Database.AllowsCallouts`)

- Sends up to 200 Accounts in **one bulk callout** to `callout:ERP_API/v1/accounts/bulk`.
- Retries `408`, `429`, `5xx` and `CalloutException` up to 3 attempts, with delays of 1, 2, 4 minutes (`System.enqueueJob(job, delay)`).
- Does **not** retry other `4xx` responses: the request itself is wrong.
- Can be started from a record-triggered Flow through `AccountSyncInvocable` ("Sync Accounts to ERP").

**Logging: `IntegrationLogger`** writes one `Integration_Log__c` per call (direction, endpoint, status, attempt, message). Log failures never break the business transaction.

## Architecture

```mermaid
flowchart LR
    ERP[(External ERP)] -->|GET / POST| RR[AccountRestResource]
    RR -->|user-mode upsert| ACC[(Account)]
    F[Record-triggered Flow] --> INV[AccountSyncInvocable]
    INV --> JOB[AccountSyncJob - Queueable]
    JOB -->|Named Credential ERP_API| ERP
    JOB -->|retry with delay| JOB
    RR --> LOG[(Integration_Log__c)]
    JOB --> LOG
```

## Tech stack

Apex REST · Queueable Apex · HTTP callouts · Named Credentials · Invocable Apex / Flow · Custom Objects · Salesforce DX · GitHub Actions

## Setup

```bash
git clone https://github.com/jamiethomas552/salesforce-rest-integration-patterns.git
cd salesforce-rest-integration-patterns
npm install
sf org create scratch --definition-file config/project-scratch-def.json --alias integ --set-default
sf project deploy start
sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 10
```

### Configure the outbound endpoint (not stored in this repo)

1. Setup → **Named Credentials** → **External Credentials**: create one for your test ERP (for example OAuth 2.0 client credentials) and a principal.
2. Create a **Named Credential** named `ERP_API` pointing at the ERP base URL and using that External Credential.
3. Give the integration user's permission set access to the External Credential principal.

No URLs, tokens or passwords are in the code; everything resolves through `callout:ERP_API`.

## Tests

- `AccountRestResourceTest`: GET found / not found / missing id; POST create then update; validation errors; malformed JSON; inbound logging.
- `AccountSyncJobTest`: success with bulk payload check; 503 schedules a retry; callout exception retried; 400 not retried; last attempt not retried; delay calculation.

Note: chained Queueables cannot run inside Apex tests, so the job records the delay it would use (`lastScheduledDelay`) and the tests assert on that.

## Security considerations

- Inbound queries and DML run in **user mode** (`WITH USER_MODE`, `AccessLevel.USER_MODE`), so the integration user's object and field permissions apply.
- Input is validated before DML; error messages do not echo stack traces.
- Outbound auth is handled by Named/External Credentials.
- `npm run scan:secrets` runs in CI and fails the build on anything that looks like a token or key.

## Limitations and next steps

- Add Platform Events or Change Data Capture as an alternative trigger for the outbound sync.
- Add an idempotency key header so the ERP can de-duplicate retried requests.
- Purge old `Integration_Log__c` records with a scheduled batch.

## License

MIT, see [LICENSE](LICENSE).
