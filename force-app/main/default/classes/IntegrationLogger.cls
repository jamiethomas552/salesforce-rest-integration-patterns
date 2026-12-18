/**
 * Buffers Integration_Log__c records and writes them in one DML statement.
 * Logging must never break the business transaction, so flush() swallows
 * and reports its own failures.
 */
public without sharing class IntegrationLogger {
    public static final String INBOUND = 'Inbound';
    public static final String OUTBOUND = 'Outbound';
    private static final Integer MAX_MESSAGE = 32000;

    private static final List<Integration_Log__c> BUFFER = new List<Integration_Log__c>();

    public static void log(
        String direction,
        String endpoint,
        Integer statusCode,
        Boolean success,
        String message,
        Integer attempt
    ) {
        BUFFER.add(
            new Integration_Log__c(
                Direction__c = direction,
                Endpoint__c = endpoint == null ? null : endpoint.left(255),
                Status_Code__c = statusCode,
                Success__c = success,
                Message__c = message == null ? null : message.left(MAX_MESSAGE),
                Attempt__c = attempt
            )
        );
    }

    public static Integer pending() {
        return BUFFER.size();
    }

    public static void flush() {
        if (BUFFER.isEmpty()) {
            return;
        }
        List<Database.SaveResult> results = Database.insert(BUFFER, false, AccessLevel.SYSTEM_MODE);
        for (Database.SaveResult result : results) {
            if (!result.isSuccess()) {
                System.debug(LoggingLevel.ERROR, 'Integration log insert failed: ' + result.getErrors());
            }
        }
        BUFFER.clear();
    }
}
