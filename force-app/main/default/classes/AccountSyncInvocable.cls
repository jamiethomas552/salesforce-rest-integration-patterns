/**
 * Lets a record-triggered Flow start the outbound sync without Apex triggers.
 */
public with sharing class AccountSyncInvocable {
    @InvocableMethod(
        label='Sync Accounts to ERP'
        description='Queues the given Accounts for an asynchronous callout to the ERP system.'
    )
    public static void sync(List<Id> accountIds) {
        if (accountIds != null && !accountIds.isEmpty()) {
            AccountSyncJob.enqueue(accountIds);
        }
    }
}
