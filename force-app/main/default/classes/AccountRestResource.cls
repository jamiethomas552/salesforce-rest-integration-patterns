/**
 * Inbound REST API for Accounts, keyed by an external system id.
 *
 *   GET  /services/apexrest/v1/accounts/{externalId}  -> 200 with Account, or 404
 *   POST /services/apexrest/v1/accounts               -> upsert by External_Id__c, 201 created / 200 updated
 *
 * Queries and DML run in user mode so the integration user's object and
 * field permissions are enforced.
 */
@RestResource(urlMapping='/v1/accounts/*')
global with sharing class AccountRestResource {
    global class ApiResponse {
        public Boolean success;
        public String salesforceId;
        public AccountPayload data;
        public List<String> errors = new List<String>();
    }

    @HttpGet
    global static void getAccount() {
        RestRequest request = RestContext.request;
        String externalId = request.requestURI.substringAfterLast('/');
        ApiResponse body = new ApiResponse();

        if (String.isBlank(externalId) || externalId == 'accounts') {
            body.success = false;
            body.errors.add('An externalId is required in the URL');
            respond(400, body, request.requestURI, null);
            return;
        }

        List<Account> matches = [
            SELECT Id, Name, External_Id__c, Industry, Phone, BillingCity, BillingState
            FROM Account
            WHERE External_Id__c = :externalId
            WITH USER_MODE
            LIMIT 1
        ];
        if (matches.isEmpty()) {
            body.success = false;
            body.errors.add('No Account found for externalId ' + externalId);
            respond(404, body, request.requestURI, null);
            return;
        }
        body.success = true;
        body.salesforceId = matches[0].Id;
        body.data = AccountPayload.fromAccount(matches[0]);
        respond(200, body, request.requestURI, matches[0].Id);
    }

    @HttpPost
    global static void upsertAccount() {
        RestRequest request = RestContext.request;
        ApiResponse body = new ApiResponse();
        AccountPayload payload;

        try {
            payload = (AccountPayload) JSON.deserialize(request.requestBody.toString(), AccountPayload.class);
        } catch (Exception e) {
            body.success = false;
            body.errors.add('Request body is not valid JSON for an Account');
            respond(400, body, request.requestURI, null);
            return;
        }

        body.errors.addAll(payload.validate());
        if (!body.errors.isEmpty()) {
            body.success = false;
            respond(400, body, request.requestURI, null);
            return;
        }

        Account record = payload.toAccount();
        Database.UpsertResult result = Database.upsert(
            record,
            Account.External_Id__c,
            false,
            AccessLevel.USER_MODE
        );
        if (!result.isSuccess()) {
            body.success = false;
            for (Database.Error error : result.getErrors()) {
                body.errors.add(error.getMessage());
            }
            respond(422, body, request.requestURI, null);
            return;
        }
        body.success = true;
        body.salesforceId = result.getId();
        respond(result.isCreated() ? 201 : 200, body, request.requestURI, result.getId());
    }

    private static void respond(Integer statusCode, ApiResponse body, String uri, Id recordId) {
        RestResponse response = RestContext.response;
        response.statusCode = statusCode;
        response.addHeader('Content-Type', 'application/json');
        response.responseBody = Blob.valueOf(JSON.serialize(body, true));

        IntegrationLogger.log(
            IntegrationLogger.INBOUND,
            uri,
            statusCode,
            statusCode < 300,
            body.errors.isEmpty() ? 'OK ' + recordId : String.join(body.errors, '; '),
            1
        );
        IntegrationLogger.flush();
    }
}
