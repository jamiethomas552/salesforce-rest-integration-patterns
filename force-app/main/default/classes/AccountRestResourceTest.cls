@IsTest
private class AccountRestResourceTest {
    private static void setRequest(String method, String uri, String body) {
        RestRequest request = new RestRequest();
        request.httpMethod = method;
        request.requestURI = uri;
        if (body != null) {
            request.requestBody = Blob.valueOf(body);
        }
        RestContext.request = request;
        RestContext.response = new RestResponse();
    }

    private static Map<String, Object> responseBody() {
        return (Map<String, Object>) JSON.deserializeUntyped(RestContext.response.responseBody.toString());
    }

    @IsTest
    static void getReturnsAccountByExternalId() {
        insert new Account(Name = 'Initech Test', External_Id__c = 'ERP-2001');
        setRequest('GET', '/services/apexrest/v1/accounts/ERP-2001', null);

        AccountRestResource.getAccount();

        Assert.areEqual(200, RestContext.response.statusCode);
        Map<String, Object> data = (Map<String, Object>) responseBody().get('data');
        Assert.areEqual('Initech Test', data.get('name'));
    }

    @IsTest
    static void getUnknownIdReturns404() {
        setRequest('GET', '/services/apexrest/v1/accounts/NOPE-1', null);
        AccountRestResource.getAccount();
        Assert.areEqual(404, RestContext.response.statusCode);
    }

    @IsTest
    static void getWithoutIdReturns400() {
        setRequest('GET', '/services/apexrest/v1/accounts', null);
        AccountRestResource.getAccount();
        Assert.areEqual(400, RestContext.response.statusCode);
    }

    @IsTest
    static void postCreatesThenUpdates() {
        String body = '{"externalId":"ERP-3001","name":"Umbrella Test","billingState":"GA"}';
        setRequest('POST', '/services/apexrest/v1/accounts', body);
        AccountRestResource.upsertAccount();
        Assert.areEqual(201, RestContext.response.statusCode);

        setRequest(
            'POST',
            '/services/apexrest/v1/accounts',
            body.replace('Umbrella Test', 'Umbrella Renamed')
        );
        AccountRestResource.upsertAccount();
        Assert.areEqual(200, RestContext.response.statusCode);

        Assert.areEqual(
            'Umbrella Renamed',
            [SELECT Name FROM Account WHERE External_Id__c = 'ERP-3001'].Name
        );
        Assert.areEqual(2, [SELECT COUNT() FROM Integration_Log__c WHERE Direction__c = 'Inbound']);
    }

    @IsTest
    static void postValidatesRequiredFields() {
        setRequest('POST', '/services/apexrest/v1/accounts', '{"name":""}');
        AccountRestResource.upsertAccount();

        Assert.areEqual(400, RestContext.response.statusCode);
        List<Object> errors = (List<Object>) responseBody().get('errors');
        Assert.areEqual(2, errors.size());
    }

    @IsTest
    static void postRejectsMalformedJson() {
        setRequest('POST', '/services/apexrest/v1/accounts', '{not json');
        AccountRestResource.upsertAccount();
        Assert.areEqual(400, RestContext.response.statusCode);
    }
}
