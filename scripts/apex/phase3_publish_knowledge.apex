// Phase 3: finalise and publish the Ascend Clinics Knowledge articles.
// Safe to re-run: only Draft versions whose title starts with "Ascend Clinics - " are touched.
// Channel visibility (IsVisibleIn*) is not writeable from Apex; set it in the article UI if needed.

final String TZ_NOTE = ' All times are US Eastern Time (ET).';

Map<String, String> externalIds = new Map<String, String>{
    'ascend-clinics-clinic-hours' => 'AC-KB-001',
    'ascend-clinics-rescheduling-cancellation-policy' => 'AC-KB-002',
    'ascend-clinics-before-your-visit' => 'AC-KB-003'
};

Map<String, String> chatAnswers = new Map<String, String>{
    'ascend-clinics-clinic-hours' =>
        'We are open Monday to Friday, 9:00 am to 5:00 pm US Eastern Time, and closed on weekends and public holidays.',
    'ascend-clinics-rescheduling-cancellation-policy' =>
        'You can move an appointment to a weekday between 9:00 am and 5:00 pm ET, up to 30 days ahead, with at least 24 hours\' notice. Shorter notice goes to our front desk.',
    'ascend-clinics-before-your-visit' =>
        'Arrive 15 minutes early and bring a photo ID, your insurance card if you have one, and any questions for your doctor.'
};

Set<String> needsTimeZone = new Set<String>{
    'ascend-clinics-clinic-hours',
    'ascend-clinics-rescheduling-cancellation-policy'
};

List<Knowledge__kav> drafts = [
    SELECT Id, KnowledgeArticleId, UrlName, Title, FAQ_Answer__c
    FROM Knowledge__kav
    WHERE PublishStatus = 'Draft' AND Language = 'en_US' AND Title LIKE 'Ascend Clinics - %'
];
System.debug('Drafts found: ' + drafts.size());

for (Knowledge__kav a : drafts) {
    if (needsTimeZone.contains(a.UrlName) && a.FAQ_Answer__c != null && !a.FAQ_Answer__c.contains('Eastern Time')) {
        a.FAQ_Answer__c = a.FAQ_Answer__c + TZ_NOTE;
    }
    if (externalIds.containsKey(a.UrlName)) {
        a.FAQ_External_ID__c = externalIds.get(a.UrlName);
        a.Chat_Answer__c = chatAnswers.get(a.UrlName);
    }
}
update drafts;

for (Knowledge__kav a : drafts) {
    KbManagement.PublishingService.publishArticle(a.KnowledgeArticleId, true);
    System.debug('Published: ' + a.Title);
}
