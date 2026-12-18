@IsTest
private class AccountSyncJobTest {
    private class StaticMock implements HttpCalloutMock {
        private final Integer statusCode;
        private final String body;
        public HttpRequest lastRequest;

        StaticMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body = body;
        }

        public HttpResponse respond(HttpRequest request) {
            lastRequest = request;
            HttpResponse response = new HttpResponse();
            response.setStatusCode(statusCode);
            response.setBody(body);
            return response;
        }
    }

    private class FailingMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            throw new CalloutException('Read timed out');
        }
    }

    @TestSetup
    static void makeAccounts() {
        insert new List<Account>{
            new Account(Name = 'Acme Test Co', External_Id__c = 'ERP-1001', BillingState = 'GA'),
            new Account(Name = 'Globex Test Inc', External_Id__c = 'ERP-1002', BillingState = 'NY')
        };
    }

    private static List<Id> accountIds() {
        return new List<Id>(new Map<Id, Account>([SELECT Id FROM Account]).keySet());
    }

    @IsTest
    static void successfulSyncSendsBulkPayloadAndLogs() {
        StaticMock mock = new StaticMock(200, '{"accepted":2}');
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        AccountSyncInvocable.sync(accountIds());
        Test.stopTest();

        Integration_Log__c log = [
            SELECT Direction__c, Status_Code__c, Success__c, Attempt__c
            FROM Integration_Log__c
        ];
        Assert.areEqual(IntegrationLogger.OUTBOUND, log.Direction__c);
        Assert.areEqual(200, log.Status_Code__c);
        Assert.isTrue(log.Success__c);
        Assert.isNull(AccountSyncJob.lastScheduledDelay, 'No retry on success');
        Assert.areEqual(AccountSyncJob.ENDPOINT, mock.lastRequest.getEndpoint());
        List<Object> sent = (List<Object>) JSON.deserializeUntyped(mock.lastRequest.getBody());
        Assert.areEqual(2, sent.size(), 'Both accounts go in one callout');
    }

    @IsTest
    static void serverErrorSchedulesRetry() {
        Test.setMock(HttpCalloutMock.class, new StaticMock(503, 'Service Unavailable'));

        Test.startTest();
        System.enqueueJob(new AccountSyncJob(accountIds()));
        Test.stopTest();

        Assert.areEqual(1, AccountSyncJob.lastScheduledDelay, 'First retry waits one minute');
        Assert.isFalse([SELECT Success__c FROM Integration_Log__c].Success__c);
    }

    @IsTest
    static void calloutExceptionIsRetried() {
        Test.setMock(HttpCalloutMock.class, new FailingMock());

        Test.startTest();
        System.enqueueJob(new AccountSyncJob(accountIds(), 2));
        Test.stopTest();

        Assert.areEqual(2, AccountSyncJob.lastScheduledDelay);
        Assert.isNull([SELECT Status_Code__c FROM Integration_Log__c].Status_Code__c);
    }

    @IsTest
    static void clientErrorIsNotRetried() {
        Test.setMock(HttpCalloutMock.class, new StaticMock(400, '{"error":"bad payload"}'));

        Test.startTest();
        System.enqueueJob(new AccountSyncJob(accountIds()));
        Test.stopTest();

        Assert.isNull(AccountSyncJob.lastScheduledDelay, '4xx must not be retried');
    }

    @IsTest
    static void lastAttemptIsNotRetried() {
        Test.setMock(HttpCalloutMock.class, new StaticMock(500, 'error'));

        Test.startTest();
        System.enqueueJob(new AccountSyncJob(accountIds(), AccountSyncJob.MAX_ATTEMPTS));
        Test.stopTest();

        Assert.isNull(AccountSyncJob.lastScheduledDelay);
    }

    @IsTest
    static void delayDoublesAndIsCapped() {
        Assert.areEqual(1, AccountSyncJob.delayFor(1));
        Assert.areEqual(4, AccountSyncJob.delayFor(3));
        Assert.areEqual(10, AccountSyncJob.delayFor(8));
        Assert.isTrue(AccountSyncJob.isRetryable(null));
        Assert.isFalse(AccountSyncJob.isRetryable(404));
    }
}
