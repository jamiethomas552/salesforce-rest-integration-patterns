/**
 * Data transfer object for Account integration messages. Keeps the external
 * contract separate from the Salesforce data model.
 */
public with sharing class AccountPayload {
    public String externalId;
    public String salesforceId;
    public String name;
    public String industry;
    public String phone;
    public String billingCity;
    public String billingState;

    public static AccountPayload fromAccount(Account record) {
        AccountPayload payload = new AccountPayload();
        payload.externalId = record.External_Id__c;
        payload.salesforceId = record.Id;
        payload.name = record.Name;
        payload.industry = record.Industry;
        payload.phone = record.Phone;
        payload.billingCity = record.BillingCity;
        payload.billingState = record.BillingState;
        return payload;
    }

    public Account toAccount() {
        return new Account(
            External_Id__c = externalId,
            Name = name,
            Industry = industry,
            Phone = phone,
            BillingCity = billingCity,
            BillingState = billingState
        );
    }

    /** Returns a list of validation errors; empty when the payload is valid. */
    public List<String> validate() {
        List<String> errors = new List<String>();
        if (String.isBlank(externalId)) {
            errors.add('externalId is required');
        } else if (externalId.length() > 40) {
            errors.add('externalId must be 40 characters or fewer');
        }
        if (String.isBlank(name)) {
            errors.add('name is required');
        }
        return errors;
    }
}
