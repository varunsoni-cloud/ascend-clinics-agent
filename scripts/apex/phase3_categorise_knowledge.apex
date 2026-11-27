// Phase 3b: tag the Ascend Clinics articles with Ascend_Clinics:Patient_Policies so the
// "Ascend Clinics Knowledge" data library can filter out the unrelated demo articles.
// Data category selections can only be added to a draft, so each published article is
// opened as a draft (the online version stays live), tagged, then republished.

final String CATEGORY_GROUP = 'Ascend_Clinics';
final String CATEGORY_NAME = 'Patient_Policies';

List<Knowledge__kav> online = [
    SELECT Id, KnowledgeArticleId, Title, FAQ_External_ID__c
    FROM Knowledge__kav
    WHERE PublishStatus = 'Online' AND Language = 'en_US' AND Title LIKE 'Ascend Clinics - %'
    ORDER BY FAQ_External_ID__c
];

Set<Id> alreadyTagged = new Set<Id>();
for (Knowledge__DataCategorySelection sel : [
    SELECT ParentId, DataCategoryGroupName FROM Knowledge__DataCategorySelection
    WHERE ParentId IN :online
]) {
    if (sel.DataCategoryGroupName == CATEGORY_GROUP) {
        alreadyTagged.add(sel.ParentId);
    }
}

Map<Id, Id> draftByArticle = new Map<Id, Id>();
for (Knowledge__kav article : online) {
    if (alreadyTagged.contains(article.Id)) {
        System.debug('Already tagged: ' + article.Title);
        continue;
    }
    draftByArticle.put(article.KnowledgeArticleId, KbManagement.PublishingService.editOnlineArticle(article.KnowledgeArticleId, false));
}

List<Knowledge__DataCategorySelection> selections = new List<Knowledge__DataCategorySelection>();
for (Id draftId : draftByArticle.values()) {
    selections.add(new Knowledge__DataCategorySelection(
        ParentId = draftId,
        DataCategoryGroupName = CATEGORY_GROUP,
        DataCategoryName = CATEGORY_NAME
    ));
}
insert selections;

for (Id articleId : draftByArticle.keySet()) {
    KbManagement.PublishingService.publishArticle(articleId, true);
}

System.debug('Tagged and republished ' + draftByArticle.size() + ' of ' + online.size() + ' Ascend Clinics articles.');
