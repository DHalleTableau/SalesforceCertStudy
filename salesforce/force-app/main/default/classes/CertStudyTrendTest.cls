@IsTest
private class CertStudyTrendTest {
    private static Cert__c cert() {
        Cert__c c = new Cert__c(Name = 'Trend Cert', Cert_Code__c = 'TREND-1', Passing_Score__c = 65,
            Domains_JSON__c = '[{"name":"Agents","weight_pct":50},{"name":"Prompts","weight_pct":50}]');
        insert c;
        return c;
    }

    private static Study_Goal__c attempt(Cert__c c, Date taken, String status, String scoresJson) {
        Study_Goal__c g = new Study_Goal__c(
            User__c = UserInfo.getUserId(), Cert__c = c.Id, Exam_Date__c = taken, Outcome_Recorded_On__c = taken,
            Status__c = status, Section_Scores_JSON__c = scoresJson
        );
        insert g;
        return g;
    }

    @IsTest
    static void trendOrdersAttemptsAndMeasuresTheLatestChange() {
        Cert__c c = cert();
        // inserted newest first on purpose: the trend must still be oldest first
        attempt(c, Date.newInstance(2026, 10, 20), 'Not passed',
            '[{"name":"Agent Design","pct":70,"domain":"Agents"},{"name":"Prompt Work","pct":60,"domain":"Prompts"},{"name":"Extra Topic","pct":55,"domain":null}]');
        attempt(c, Date.newInstance(2026, 9, 1), 'Not passed',
            '[{"name":"Agent Design","pct":50,"domain":"Agents"},{"name":"Prompt Work","pct":62,"domain":"Prompts"}]');
        attempt(c, Date.newInstance(2026, 11, 1), 'Passed', null); // no scores: left out

        CertStudyService.Trend t = CertStudyService.scoreTrend(UserInfo.getUserId(), 'TREND-1');
        System.assertEquals(2, t.attempts.size());
        System.assertEquals(Date.newInstance(2026, 9, 1), t.attempts[0].takenOn);
        System.assertEquals(3, t.sections.size());
        Map<String, CertStudyService.TrendSection> byName = new Map<String, CertStudyService.TrendSection>();
        for (CertStudyService.TrendSection s : t.sections) byName.put(s.name, s);
        System.assertEquals(20, byName.get('Agents').change);
        System.assertEquals(-2, byName.get('Prompts').change);
        System.assertEquals(null, byName.get('Extra Topic').pcts[0], 'not reported on the first attempt');
        System.assertEquals(55, byName.get('Extra Topic').pcts[1]);
        System.assertEquals(null, byName.get('Extra Topic').change, 'only one reading, so no change');
        System.assertEquals(65, t.passingScore);
    }

    @IsTest
    static void unreadableScoresAreSkippedAndBadCertsRejected() {
        Cert__c c = cert();
        attempt(c, Date.newInstance(2026, 9, 1), 'Not passed', 'not json');
        System.assertEquals(0, CertStudyService.scoreTrend(UserInfo.getUserId(), 'TREND-1').attempts.size());
        try {
            CertStudyService.scoreTrend(UserInfo.getUserId(), 'NOPE');
            System.assert(false, 'unknown cert should throw');
        } catch (CertStudyService.ServiceException e) {
            System.assert(e.getMessage().contains('not found'));
        }
    }

    @IsTest
    static void controllerLabelsAttemptsAndFlagsDirection() {
        Cert__c c = cert();
        attempt(c, Date.newInstance(2026, 9, 1), 'Not passed',
            '[{"name":"Agent Design","pct":50,"domain":"Agents"},{"name":"Prompt Work","pct":62,"domain":"Prompts"}]');
        attempt(c, Date.newInstance(2026, 10, 20), 'Not passed',
            '[{"name":"Agent Design","pct":70,"domain":"Agents"},{"name":"Prompt Work","pct":62,"domain":"Prompts"}]');
        CertStudyController.TrendView v = CertStudyController.getScoreTrend('TREND-1');
        System.assertEquals(2, v.attempts.size());
        System.assert(v.attempts[0].label.startsWith('Attempt 1'));
        Map<String, CertStudyController.TrendSectionView> byName = new Map<String, CertStudyController.TrendSectionView>();
        for (CertStudyController.TrendSectionView s : v.sections) byName.put(s.name, s);
        System.assertEquals('up', byName.get('Agents').direction);
        System.assertEquals('+20 points', byName.get('Agents').changeText);
        System.assertEquals('same', byName.get('Prompts').direction);
        System.assertEquals(true, byName.get('Agents').cells[0].belowPass);
        System.assertEquals(false, byName.get('Agents').cells[1].belowPass);
        System.assertEquals('50%', byName.get('Agents').cells[0].text);
        try {
            CertStudyController.getScoreTrend('NOPE');
            System.assert(false, 'should throw');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @IsTest
    static void practiceSitsBesideTheRealExam() {
        Cert__c c = cert();
        attempt(c, Date.today().addDays(-10), 'Not passed',
            '[{"name":"Agent Design","pct":50,"domain":"Agents"},{"name":"Prompt Work","pct":80,"domain":"Prompts"}]');
        Study_Session__c s = new Study_Session__c(
            User_Key__c = 'trend@example.com', User__c = UserInfo.getUserId(), Cert_Codes__c = ';' + c.Id + ';',
            Mode__c = 'Practice', Status__c = 'Ended', Started_At__c = DateTime.now(), Last_Activity__c = DateTime.now()
        );
        insert s;
        List<Question__c> qs = new List<Question__c>();
        for (Integer i = 0; i < 6; i++) {
            qs.add(new Question__c(Cert__c = c.Id, Stem__c = 'Q' + i, Format__c = 'single', Domain__c = 'Agents',
                Options_JSON__c = '[{"key":"A","text":"a"},{"key":"B","text":"b"}]', Correct_JSON__c = '["A"]',
                Feedback_MD__c = 'f', Status__c = 'Answered', Study_Session__c = s.Id));
        }
        insert qs;
        List<Answer__c> answers = new List<Answer__c>();
        for (Integer i = 0; i < qs.size(); i++) {
            // 5 of 6 right today; one old answer before the exam counts only toward all-time
            answers.add(new Answer__c(Study_Session__c = s.Id, Question__c = qs[i].Id, User_Answer__c = 'A',
                Is_Correct__c = i < 5, Answered_At__c = i == 5 ? DateTime.now().addDays(-20) : DateTime.now()));
        }
        insert answers;

        CertStudyService.Trend t = CertStudyService.scoreTrend(UserInfo.getUserId(), 'TREND-1');
        System.assertEquals(Date.today().addDays(-10), t.practiceSince);
        CertStudyService.TrendSection agents;
        for (CertStudyService.TrendSection sec : t.sections) if (sec.name == 'Agents') agents = sec;
        System.assertEquals(5, agents.practiceSince.answered, 'only answers after the attempt');
        System.assertEquals(100, agents.practiceSince.pct());
        System.assertEquals(6, agents.practiceAll.answered);

        CertStudyController.TrendView v = CertStudyController.getScoreTrend('TREND-1');
        Map<String, CertStudyController.TrendSectionView> byName = new Map<String, CertStudyController.TrendSectionView>();
        for (CertStudyController.TrendSectionView sv : v.sections) byName.put(sv.name, sv);
        System.assertEquals('+50 points', byName.get('Agents').gapText);
        System.assert(byName.get('Agents').bigGap, 'practice far above the real exam is flagged');
        System.assertEquals('', byName.get('Prompts').gapText, 'no practice there yet, so no gap');
        System.assertEquals('100% (5)', byName.get('Agents').practiceSinceText);
        System.assert(v.practiceSinceLabel.startsWith('Practice since'));
    }
}

