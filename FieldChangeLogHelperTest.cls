@IsTest
private class FieldChangeLogHelperTest {

    /**
     * @description
     * Creates all required test data for FieldChangeLogHelper tests.
     * This setup mimics real OPC data relationships including:
     * Case, PublicComplaint, Litigation, Contact, Subject, Case Action, Subtype, and Task.
     */
    @testSetup
    static void testSetup(){

        // Create users required for runAs context
        User admUser = FDICUtil.createUser('James', 'Beth', 'opcAdmin@testfdic.gov', '', 'System Administrator', 'OPCZ', true);
        User opcUser = FDICUtil.createUser('Smith', 'Jane', 'opcIntakeSpecialist@testfdic.gov', '', 'Intake Specialist', 'OPC User', 'OPCA', true);
        User opcChUser = FDICUtil.createUser('Smith', 'Jane', 'opcChiefInvestigations@testfdic.gov', '', 'Chief Investigations', 'OPC User', 'OPCB', true);

        // Retrieve record type IDs dynamically (avoids hardcoding)
        Id caseRecordTypeId = Schema.SObjectType.Case.getRecordTypeInfosByDeveloperName().get('OPC_Case').getRecordTypeId();
        Id contactRecordTypeId = Schema.SObjectType.Contact.getRecordTypeInfosByDeveloperName().get('FDIC_Employee').getRecordTypeId();
        Id litigationRecordTypeId = Schema.SObjectType.Litigation__c.getRecordTypeInfosByDeveloperName().get('OPC_Litigation_Case').getRecordTypeId();

        System.runAs(admUser){

            // Create Case
            Case opcCase = new Case(
                Subject = 'OPC Test Case',
                Status = 'New',
                RecordTypeId = caseRecordTypeId
            );
            insert opcCase;

            // Create Public Complaint linked to Case
            PublicComplaint publicComplaint = new PublicComplaint();
            publicComplaint.OPC_Case__c = opcCase.Id;
            publicComplaint.IncidentDate = System.today();
            insert publicComplaint;

            // Create Litigation
            Litigation__c opcLitigation = new Litigation__c();
            opcLitigation.RecordTypeId = litigationRecordTypeId;
            insert opcLitigation;

            // Create Contact
            Contact opcContact = new Contact();
            opcContact.RecordTypeId = contactRecordTypeId;
            opcContact.FirstName = 'Test';
            opcContact.LastName = 'Contact';
            opcContact.Email = 'testfdicuser@fdic.test.gov';
            insert opcContact;

            // Create Subject linked to Case and Contact
            Subject__c opcSubject = new Subject__c();
            opcSubject.Case__c = opcCase.Id;
            opcSubject.Subject__c = opcContact.Id;
            insert opcSubject;

            // Create Case Action linked to Case and Subject
            Case_Action__c opcCaseAction = new Case_Action__c();
            opcCaseAction.Case__c = opcCase.Id;
            opcCaseAction.RecordTypeId = Schema.SObjectType.Case_Action__c
                .getRecordTypeInfosByDeveloperName()
                .get('OPC_Case')
                .getRecordTypeId();
            opcCaseAction.Subject__c = opcSubject.Id;
            insert opcCaseAction;

            // Create Subtype
            Subtype__c opcSubtype = new Subtype__c();
            opcSubtype.Type__c = 'Harassment FDIC Directive 2710.63';
            opcSubtype.Subtype__c = 'Other';
            opcSubtype.Subject__c = opcSubject.Id;
            opcSubtype.Substantiated__c = 'No';
            insert opcSubtype;

            // Create Task linked to Case
            Task opcTask = new Task();
            opcTask.RecordTypeId = Schema.SObjectType.Task
                .getRecordTypeInfosByDeveloperName()
                .get('OPC_Task')
                .getRecordTypeId();
            opcTask.WhatId = opcCase.Id;
            opcTask.Priority = 'Normal';
            opcTask.Status = 'Accepted';
            opcTask.Subject = 'Create ALIS Matter';
            opcTask.OwnerId = admUser.Id;
            opcTask.TaskSubtype = 'Task';
            opcTask.ActivityDate = System.today();
            opcTask.Vendor__c = 'Dentons';
            opcTask.Description = 'test';
            insert opcTask;
        }
    }

    /**
     * @description
     * Validates that field changes on Task records are detected and logged correctly.
     */
    @IsTest
    static void testLogAllChangesForTask() {

        Task oldTask = [
            SELECT Id, WhatId, Description
            FROM Task
            LIMIT 1
        ];

        // Clone and modify field to simulate update
        Task newTask = oldTask.clone(false, true, false, false);
        newTask.Id = oldTask.Id;
        newTask.Description = 'Updated test description';

        Test.startTest();

        FieldChangeLogHelper.logAllChanges(
            'Task',
            'WhatId',
            new Map<Id, SObject>{ oldTask.Id => oldTask },
            new Map<Id, SObject>{ newTask.Id => newTask }
        );

        Test.stopTest();

        // Validate log record
        List<Case_Notes__c> logs = [
            SELECT Field_Name__c, Old_Value__c, New_Value__c
            FROM Case_Notes__c
            WHERE Object_Name__c = 'Task'
        ];

        System.assertEquals(1, logs.size(), 'Expected one log entry');
        System.assertEquals('Description', logs[0].Field_Name__c);
        System.assertEquals('test', logs[0].Old_Value__c);
        System.assertEquals('Updated test description', logs[0].New_Value__c);
    }

    /**
     * @description
     * Ensures no logs are created when no field values change.
     */
    @IsTest
    static void testLogAllChangesForCaseAction_NoChange() {

        Case_Action__c oldAction = [
            SELECT Id, Case__c, Subject__c
            FROM Case_Action__c
            LIMIT 1
        ];

        Case_Action__c newAction = oldAction.clone(false, true, false, false);
        newAction.Id = oldAction.Id;

        Test.startTest();

        FieldChangeLogHelper.logAllChanges(
            'Case_Action__c',
            'Case__c',
            new Map<Id, SObject>{ oldAction.Id => oldAction },
            new Map<Id, SObject>{ newAction.Id => newAction }
        );

        Test.stopTest();

        Integer countLogs = [
            SELECT COUNT()
            FROM Case_Notes__c
            WHERE Object_Name__c = 'Case_Action__c'
        ];

        System.assertEquals(0, countLogs, 'No logs should be created when values do not change');
    }

    /**
     * @description
     * Verifies that deleted records are logged properly.
     */
    @IsTest
    static void testLogDeletedRecords() {

        Case_Action__c oldAction = [
            SELECT Id, Case__c
            FROM Case_Action__c
            LIMIT 1
        ];

        Test.startTest();

        FieldChangeLogHelper.logDeletedRecords(
            'Case_Action__c',
            'Case__c',
            new List<SObject>{ oldAction }
        );

        Test.stopTest();

        List<Case_Notes__c> logs = [
            SELECT Field_Name__c, Old_Value__c, New_Value__c, Category__c
            FROM Case_Notes__c
            WHERE Category__c = 'Deleted'
        ];

        System.assertEquals(1, logs.size(), 'Expected one deleted log');
        System.assertEquals('Record Deleted', logs[0].Field_Name__c);
        System.assertEquals('Record existed', logs[0].Old_Value__c);
        System.assertEquals('Record deleted', logs[0].New_Value__c);
    }

    /**
     * @description
     * Confirms helper handles null and empty inputs safely without throwing exceptions.
     */
    @IsTest
    static void testNullSafety() {

        Test.startTest();

        FieldChangeLogHelper.logAllChanges('Task', 'WhatId', null, null);
        FieldChangeLogHelper.logDeletedRecords('Task', 'WhatId', new List<SObject>());

        Test.stopTest();

        System.assert(true, 'Execution completed without exceptions');
    }
}