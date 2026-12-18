/**
 * Sends changed Accounts to an external ERP system in one bulk callout and
 * retries transient failures with an increasing delay.
 *
 * - Endpoint and authentication come from the ERP_API Named Credential,
 *   so no URLs or secrets live in code.
 * - 2xx: success. 408/429/5xx and callout exceptions: retried up to MAX_ATTEMPTS.
 *   Other 4xx: logged and not retried (the request itself is wrong).
 * - Every attempt is written to Integration_Log__c.
 */
public with sharing class AccountSyncJob implements Queueable, Database.AllowsCallouts {
    public static final String ENDPOINT = 'callout:ERP_API/v1/accounts/bulk';
    public static final Integer MAX_ATTEMPTS = 3;
    public static final Integer MAX_RECORDS = 200;
    private static final Set<Integer> RETRYABLE = new Set<Integer>{ 408, 429, 500, 502, 503, 504 };

    @TestVisible
    private static Integer lastScheduledDelay;

    private final List<Id> accountIds;
    private final Integer attempt;

    public AccountSyncJob(List<Id> accountIds) {
        this(accountIds, 1);
    }

    @TestVisible
    private AccountSyncJob(List<Id> accountIds, Integer attempt) {
        this.accountIds = accountIds;
        this.attempt = attempt;
    }

    /** Enqueues one job per MAX_RECORDS Accounts. */
    public static void enqueue(List<Id> accountIds) {
        List<Id> chunk = new List<Id>();
        for (Id accountId : accountIds) {
            chunk.add(accountId);
            if (chunk.size() == MAX_RECORDS) {
                System.enqueueJob(new AccountSyncJob(chunk));
                chunk = new List<Id>();
            }
        }
        if (!chunk.isEmpty()) {
            System.enqueueJob(new AccountSyncJob(chunk));
        }
    }

    public void execute(QueueableContext context) {
        List<AccountPayload> payloads = new List<AccountPayload>();
        for (Account record : [
            SELECT Id, Name, External_Id__c, Industry, Phone, BillingCity, BillingState
            FROM Account
            WHERE Id IN :accountIds
            WITH USER_MODE
        ]) {
            payloads.add(AccountPayload.fromAccount(record));
        }
        if (payloads.isEmpty()) {
            return;
        }

        Integer statusCode;
        String message;
        try {
            HttpRequest request = new HttpRequest();
            request.setEndpoint(ENDPOINT);
            request.setMethod('POST');
            request.setTimeout(20000);
            request.setHeader('Content-Type', 'application/json');
            request.setBody(JSON.serialize(payloads, true));
            HttpResponse response = new Http().send(request);
            statusCode = response.getStatusCode();
            message = response.getBody();
        } catch (CalloutException e) {
            message = 'Callout failed: ' + e.getMessage();
        }

        Boolean success = statusCode != null && statusCode >= 200 && statusCode < 300;
        IntegrationLogger.log(
            IntegrationLogger.OUTBOUND,
            ENDPOINT,
            statusCode,
            success,
            payloads.size() + ' account(s). ' + message,
            attempt
        );

        if (!success && isRetryable(statusCode) && attempt < MAX_ATTEMPTS) {
            scheduleRetry();
        }
        IntegrationLogger.flush();
    }

    @TestVisible
    private static Boolean isRetryable(Integer statusCode) {
        return statusCode == null || RETRYABLE.contains(statusCode);
    }

    /** Delay doubles per attempt: 1, 2, 4 ... minutes (platform maximum is 10). */
    @TestVisible
    private static Integer delayFor(Integer attempt) {
        return Math.min(10, (Integer) Math.pow(2, attempt - 1));
    }

    private void scheduleRetry() {
        lastScheduledDelay = delayFor(attempt);
        // Chained Queueables cannot be executed inside Apex tests, so tests
        // assert on lastScheduledDelay instead of the enqueued job.
        if (!Test.isRunningTest()) {
            System.enqueueJob(new AccountSyncJob(accountIds, attempt + 1), lastScheduledDelay);
        }
    }
}
