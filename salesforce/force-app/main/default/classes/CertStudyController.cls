/**
 * Backend for the certStudy Lightning web component (in-org practice app).
 * Thin layer over CertStudyService's core methods: same sessions, pool,
 * grading and summaries as the Agentforce agent, but returned as structured
 * data so the page can show the explanation until the learner clicks Next.
 * No model calls happen here; question generation stays in CertStudyPoolJob.
 *
 * Learner identity = the logged-in user's email (CertStudyService.resolveUserKey).
 */
public with sharing class CertStudyController {

    // ------------------------------------------------------------------ DTOs

    public class CertOption {
        @AuraEnabled public String code;
        @AuraEnabled public String name;
        @AuraEnabled public Boolean isAggregate;
        @AuraEnabled public String status;       // Retiring / Retired / Renamed; null = active
        @AuraEnabled public String retiresOn;    // e.g. "Feb 1, 2027"
        @AuraEnabled public String pathForward;
        @AuraEnabled public List<String> prereqs = new List<String>(); // direct prerequisite names
    }

    public class OptionView {
        @AuraEnabled public String key;
        @AuraEnabled public String text;
        @AuraEnabled public Boolean isCorrect;
        @AuraEnabled public Boolean wasChosen;
        @AuraEnabled public String explanation;
    }

    public class QuestionView {
        @AuraEnabled public String id;
        @AuraEnabled public Integer questionNumber;
        @AuraEnabled public String certName;
        @AuraEnabled public String domain;
        @AuraEnabled public Integer difficulty;
        @AuraEnabled public String stem;
        @AuraEnabled public List<OptionView> options = new List<OptionView>();
        @AuraEnabled public Integer chooseCount;
        /** After answering only: the "Read it literally" note (v0.16.0 questions). */
        @AuraEnabled public String readLiterally;
    }

    public class CertOverview {
        @AuraEnabled public String name;
        @AuraEnabled public Boolean isAggregate;
        @AuraEnabled public Integer numQuestions;
        @AuraEnabled public Integer durationMin;
        @AuraEnabled public Integer passingScore;
        @AuraEnabled public String domains;
    }

    public class DomainView {
        @AuraEnabled public String name;
        @AuraEnabled public Decimal weight;
        @AuraEnabled public Integer quota;
        @AuraEnabled public Integer answered;
        @AuraEnabled public Integer correct;
        @AuraEnabled public Integer pct;
        @AuraEnabled public Boolean likelyPass;
    }

    public class TestResultView {
        @AuraEnabled public String certName;
        @AuraEnabled public Boolean passed;
        @AuraEnabled public Integer officialPct;
        @AuraEnabled public Integer passing;
        @AuraEnabled public Boolean passingEstimated;
        @AuraEnabled public Integer correct;
        @AuraEnabled public Integer target;
        @AuraEnabled public Integer scoredTarget;
        @AuraEnabled public Integer unscoredCount;
        @AuraEnabled public Integer answered;
        @AuraEnabled public Integer unanswered;
        @AuraEnabled public Integer answeredPct;
        @AuraEnabled public Boolean answeredLikelyPass;
        @AuraEnabled public Boolean incomplete;
        @AuraEnabled public Boolean timedOut;
        @AuraEnabled public Integer elapsedSeconds;
        @AuraEnabled public Integer limitMin;
        @AuraEnabled public Boolean strictTimer;
        @AuraEnabled public List<DomainView> domains = new List<DomainView>();
        @AuraEnabled public List<String> recommendations = new List<String>();
        @AuraEnabled public List<MissedView> missed = new List<MissedView>();
        @AuraEnabled public List<StudyLinkView> studyLinks = new List<StudyLinkView>();
        @AuraEnabled public List<TrapView> traps = new List<TrapView>();
    }

    public class TrapView {
        @AuraEnabled public String trapType;
        @AuraEnabled public String label;
        @AuraEnabled public Integer count;
        @AuraEnabled public Integer pct;
    }

    public class ConfidenceView {
        @AuraEnabled public String level;
        @AuraEnabled public Integer answered;
        @AuraEnabled public Integer correct;
        @AuraEnabled public Integer pct;
    }

    public class ReviewItemView {
        @AuraEnabled public String answerId;
        @AuraEnabled public Integer position;
        @AuraEnabled public String answer;
        @AuraEnabled public Boolean marked;
        @AuraEnabled public String preview;
    }

    /** One answered test question opened from the review screen. */
    public class ReviewQuestionView {
        @AuraEnabled public String answerId;
        @AuraEnabled public Integer position;
        @AuraEnabled public QuestionView question; // no key, no explanations
        @AuraEnabled public List<String> chosen = new List<String>();
        @AuraEnabled public Boolean marked = false;
        @AuraEnabled public Integer elapsedSeconds;
        @AuraEnabled public Boolean clockRunning;
    }

    public class SessionView {
        @AuraEnabled public Boolean hasActiveSession = false;
        // test mode
        @AuraEnabled public Boolean isTest = false;
        @AuraEnabled public Boolean isPaused = false;
        @AuraEnabled public Boolean strictTimer = false;
        @AuraEnabled public Boolean clockRunning = false;
        @AuraEnabled public Integer elapsedSeconds = 0;
        @AuraEnabled public Integer timeLimitMin;
        @AuraEnabled public Integer questionTarget;
        @AuraEnabled public TestResultView testResult; // set once a test is scored
        @AuraEnabled public List<CertOverview> certs = new List<CertOverview>();
        @AuraEnabled public Integer answered = 0;
        @AuraEnabled public Integer correct = 0;
        @AuraEnabled public QuestionView question; // null = still generating
        @AuraEnabled public String waitMessage; // why there is no question yet (set only when question is null)
        @AuraEnabled public String focusNote;   // weak-area focus line for the session screen (null when off)
        // test review screen (v0.16.0): shown when every question is answered, or on request mid-test
        @AuraEnabled public Boolean reviewMode = false;
        @AuraEnabled public Boolean allAnswered = false;
        @AuraEnabled public Integer markedCount = 0;
        @AuraEnabled public List<ReviewItemView> review = new List<ReviewItemView>();
        // prerequisite prompt (start only)
        @AuraEnabled public String pendingCode;
        @AuraEnabled public String pendingCertName;
        @AuraEnabled public List<String> pendingPrereqNames;
        @AuraEnabled public String error;
    }

    public class GradeView {
        @AuraEnabled public String status;
        @AuraEnabled public Boolean isCorrect;
        @AuraEnabled public List<String> chosen;
        @AuraEnabled public List<String> correctKeys;
        @AuraEnabled public Integer answered;
        @AuraEnabled public Integer correct;
        @AuraEnabled public QuestionView question; // the graded question, with per-option explanations
        @AuraEnabled public String rawFeedback;    // fallback if explanations couldn't be split per option
    }

    public class AreaView {
        @AuraEnabled public String label;
        @AuraEnabled public Integer correct;
        @AuraEnabled public Integer total;
        @AuraEnabled public Integer pct;
    }

    public class MissedView {
        @AuraEnabled public String stem;
        @AuraEnabled public String correctAnswer;
        @AuraEnabled public String yourAnswer;
        @AuraEnabled public String feedback;
        @AuraEnabled public String confidence; // Sure, Unsure, Guess or null
        @AuraEnabled public String trapText;   // learner-facing names of the trap(s) chosen, or null
        @AuraEnabled public String certName;
    }

    private static MissedView toMissed(Answer__c a) {
        MissedView m = new MissedView();
        m.stem = a.Question__r.Stem__c;
        m.correctAnswer = describe(a.Question__r.Options_JSON__c, a.Question__r.Correct_JSON__c);
        m.yourAnswer = a.User_Answer__c;
        m.feedback = a.Question__r.Feedback_MD__c;
        m.confidence = a.Confidence__c;
        m.certName = a.Question__r.Cert__r == null ? null : a.Question__r.Cert__r.Name;
        if (String.isNotBlank(a.Trap_Types__c)) {
            List<String> labels = new List<String>();
            for (String t : a.Trap_Types__c.split(';')) if (String.isNotBlank(t)) labels.add(CertStudyService.trapLabel(t));
            m.trapText = String.join(labels, '; ');
        }
        return m;
    }

    private static List<TrapView> toTrapViews(List<CertStudyService.TrapStat> stats) {
        List<TrapView> out = new List<TrapView>();
        for (CertStudyService.TrapStat st : stats) {
            TrapView t = new TrapView();
            t.trapType = st.trapType;
            t.label = st.label;
            t.count = st.count;
            t.pct = st.pct;
            out.add(t);
        }
        return out;
    }

    private static List<ConfidenceView> toConfidenceViews(List<CertStudyService.ConfidenceStat> stats) {
        List<ConfidenceView> out = new List<ConfidenceView>();
        for (CertStudyService.ConfidenceStat st : stats) {
            ConfidenceView c = new ConfidenceView();
            c.level = st.level;
            c.answered = st.answered;
            c.correct = st.correct;
            c.pct = st.pct();
            out.add(c);
        }
        return out;
    }

    public class StudyLinkView {
        @AuraEnabled public String title;
        @AuraEnabled public String url;
        @AuraEnabled public String linkType;
        @AuraEnabled public String certName;
        @AuraEnabled public DateTime firstSuggested;
        @AuraEnabled public DateTime lastSuggested;
    }

    public class SummaryView {
        @AuraEnabled public List<StudyLinkView> studyLinks = new List<StudyLinkView>();
        @AuraEnabled public String error;
        @AuraEnabled public Boolean hasSession = false;
        @AuraEnabled public Boolean sessionActive = false;
        @AuraEnabled public Integer answered = 0;
        @AuraEnabled public Integer correct = 0;
        @AuraEnabled public Integer pct = 0;
        @AuraEnabled public List<AreaView> areas = new List<AreaView>();
        @AuraEnabled public List<MissedView> missed = new List<MissedView>();
        @AuraEnabled public List<TrapView> traps = new List<TrapView>();
        @AuraEnabled public List<ConfidenceView> confidence = new List<ConfidenceView>();
    }

    public class HistoryArea {
        @AuraEnabled public String label;
        @AuraEnabled public Integer correct;
        @AuraEnabled public Integer total;
        @AuraEnabled public Integer pct;
    }

    public class HistorySession {
        @AuraEnabled public String id;
        @AuraEnabled public Boolean isTest;
        @AuraEnabled public String certNames;
        @AuraEnabled public DateTime startedAt;
        @AuraEnabled public Boolean active;
        @AuraEnabled public Integer answered;
        @AuraEnabled public Integer correct;
        @AuraEnabled public Integer pct;
        @AuraEnabled public Integer target;      // tests
        @AuraEnabled public Integer officialPct; // tests: correct / target
        @AuraEnabled public Boolean passed;      // tests
        @AuraEnabled public Boolean completed;   // tests: scored
    }

    public class HistoryView {
        @AuraEnabled public Integer totalAnswered = 0;
        @AuraEnabled public Integer totalCorrect = 0;
        @AuraEnabled public Integer overallPct = 0;
        @AuraEnabled public Integer sessionsCount = 0;
        @AuraEnabled public Integer testsTaken = 0;
        @AuraEnabled public Integer testsPassed = 0;
        @AuraEnabled public List<HistoryArea> weakAreas = new List<HistoryArea>();
        @AuraEnabled public List<HistorySession> sessions = new List<HistorySession>();
        @AuraEnabled public List<StudyLinkView> suggestedLinks = new List<StudyLinkView>(); // every link ever shown, newest first
        @AuraEnabled public Integer typedMisses = 0;
        @AuraEnabled public List<TrapView> traps = new List<TrapView>();
        @AuraEnabled public List<ConfidenceView> confidence = new List<ConfidenceView>();
        @AuraEnabled public List<MissedView> sureWrong = new List<MissedView>();
    }

    public class DetailView {
        @AuraEnabled public String error;
        @AuraEnabled public SummaryView practice;
        @AuraEnabled public TestResultView test;
    }

    public static final Integer HISTORY_SESSIONS = 50;
    public static final Integer WEAK_AREA_MIN_ANSWERS = 2;
    public static final Integer WEAK_AREAS_SHOWN = 8;

    // --------------------------------------------------------------- methods

    @AuraEnabled
    public static List<CertOption> listCerts() {
        List<CertOption> out = new List<CertOption>();
        // Queried in the without-sharing service: Cert__c is Private for external users.
        Map<Id, List<String>> prereqs = CertStudyService.prereqNamesByCert();
        for (Cert__c c : CertStudyService.usableCerts()) {
            CertOption o = new CertOption();
            if (prereqs.containsKey(c.Id)) o.prereqs = prereqs.get(c.Id);
            o.code = c.Cert_Code__c;
            o.name = c.Name;
            o.isAggregate = c.Is_Aggregate__c;
            o.status = c.Exam_Status__c;
            o.retiresOn = c.Retires_On__c == null
                ? null
                : Datetime.newInstanceGmt(c.Retires_On__c, Time.newInstance(0, 0, 0, 0)).formatGmt('MMM d, yyyy');
            o.pathForward = c.Path_Forward__c;
            out.add(o);
        }
        return out;
    }

    /** Cert codes the current learner has marked as earned. */
    @AuraEnabled
    public static List<String> getEarnedCerts() {
        try {
            return CertStudyService.earnedCertCodes(UserInfo.getUserId());
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    // ---------------------------------------------- upcoming exams (study goals)

    public class GoalView {
        @AuraEnabled public String id;
        @AuraEnabled public String certCode;
        @AuraEnabled public String certName;
        @AuraEnabled public String examDate;      // ISO yyyy-MM-dd for the date input; null = none
        @AuraEnabled public String examDateLabel; // e.g. "Dec 3, 2026"
        @AuraEnabled public Integer daysLeft;     // null when no date; negative once passed
        @AuraEnabled public Boolean overdue;      // date passed, outcome not recorded yet
    }

    private static List<GoalView> toGoalViews(List<CertStudyService.GoalRow> rows) {
        List<GoalView> out = new List<GoalView>();
        Date today = Date.today();
        for (CertStudyService.GoalRow r : rows) {
            GoalView v = new GoalView();
            v.id = String.valueOf(r.id);
            v.certCode = r.certCode;
            v.certName = r.certName;
            v.overdue = r.overdue == true;
            if (r.examDate != null) {
                v.examDate = String.valueOf(r.examDate); // yyyy-MM-dd
                v.examDateLabel = DateTime.newInstance(r.examDate, Time.newInstance(12, 0, 0, 0)).format('MMM d, yyyy');
                v.daysLeft = today.daysBetween(r.examDate);
            }
            out.add(v);
        }
        return out;
    }

    /** The learner's open "studying for" exams. */
    @AuraEnabled
    public static List<GoalView> getGoals() {
        try {
            return toGoalViews(CertStudyService.openGoals(UserInfo.getUserId()));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Add an exam to study for, or change its date. examDate is yyyy-MM-dd or blank for no date. */
    @AuraEnabled
    public static List<GoalView> saveGoal(String certCode, String examDate) {
        try {
            Date d = String.isBlank(examDate) ? null : Date.valueOf(examDate);
            return toGoalViews(CertStudyService.saveGoal(UserInfo.getUserId(), certCode, d));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    @AuraEnabled
    public static List<GoalView> removeGoal(String goalId) {
        try {
            return toGoalViews(CertStudyService.removeGoal(UserInfo.getUserId(), goalId));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** After the exam date: did the learner pass? A pass also marks the cert as earned. */
    @AuraEnabled
    public static List<GoalView> recordGoalOutcome(String goalId, Boolean passed) {
        try {
            return toGoalViews(CertStudyService.recordOutcome(UserInfo.getUserId(), goalId, passed));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    // ---- exam section scores (after a failed exam)

    public class ScoreRowView {
        @AuraEnabled public String name;
        @AuraEnabled public Decimal pct;
        @AuraEnabled public String domain;
    }

    public class ScorePreviewView {
        @AuraEnabled public String certName;
        @AuraEnabled public Integer passingScore;
        @AuraEnabled public Boolean passingEstimated;
        @AuraEnabled public List<String> domains;
        @AuraEnabled public List<ScoreRowView> rows = new List<ScoreRowView>();
    }

    public class ExamFocusView {
        @AuraEnabled public String certCode;
        @AuraEnabled public String certName;
        @AuraEnabled public String recordedLabel; // e.g. "Nov 12, 2026"
    }

    public class ExamHistoryView {
        @AuraEnabled public String id;
        @AuraEnabled public String certCode;
        @AuraEnabled public String certName;
        @AuraEnabled public String status;       // Passed, Not passed, Dropped
        @AuraEnabled public String examDateLabel;
        @AuraEnabled public String outcomeLabel;
        @AuraEnabled public Boolean hasScores;
        @AuraEnabled public Boolean canEditScores; // only a "Not passed" exam can carry section scores
    }

    private static String dateLabel(Date d) {
        return d == null ? null : DateTime.newInstance(d, Time.newInstance(12, 0, 0, 0)).format('MMM d, yyyy');
    }

    /** Completed exams (passed, not passed, dropped). They stay available here; they are only filtered from the main list. */
    @AuraEnabled
    public static List<ExamHistoryView> getExamHistory() {
        try {
            List<ExamHistoryView> out = new List<ExamHistoryView>();
            for (CertStudyService.ExamRow r : CertStudyService.examHistory(UserInfo.getUserId())) {
                ExamHistoryView v = new ExamHistoryView();
                v.id = String.valueOf(r.id);
                v.certCode = r.certCode;
                v.certName = r.certName;
                v.status = r.status;
                v.examDateLabel = dateLabel(r.examDate);
                v.outcomeLabel = dateLabel(r.outcomeOn);
                v.hasScores = r.hasScores;
                v.canEditScores = r.status == CertStudyService.GOAL_NOT_PASSED;
                out.add(v);
            }
            return out;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Add an attempt that already happened. Returns the new record's Id (to open its scores). */
    @AuraEnabled
    public static String addPastExam(String certCode, String examDate, Boolean passed) {
        try {
            Date d = String.isBlank(examDate) ? null : Date.valueOf(examDate);
            return String.valueOf(CertStudyService.addPastExam(UserInfo.getUserId(), certCode, d, passed));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Delete a completed exam record (and its scores). Returns the remaining completed exams. */
    @AuraEnabled
    public static List<ExamHistoryView> deleteExam(String goalId) {
        try {
            CertStudyService.deleteCompletedExam(UserInfo.getUserId(), goalId);
            return getExamHistory();
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    public class TrendAttemptView {
        @AuraEnabled public String id;
        @AuraEnabled public String label;
        @AuraEnabled public String status;
    }

    public class TrendCellView {
        @AuraEnabled public String key;
        @AuraEnabled public String text;
        @AuraEnabled public Boolean belowPass;
    }

    public class TrendSectionView {
        @AuraEnabled public String name;
        @AuraEnabled public List<TrendCellView> cells = new List<TrendCellView>();
        @AuraEnabled public String changeText;
        @AuraEnabled public String direction; // up, down, same or none
        // practice vs the real exam (v0.16.0)
        @AuraEnabled public String practiceSinceText; // e.g. "82% (17)" or "-"
        @AuraEnabled public String practiceAllText;
        @AuraEnabled public String gapText;           // practice since minus latest exam score, e.g. "+21 points"
        @AuraEnabled public Boolean bigGap = false;   // practice is 15+ points above the real exam
    }

    public class TrendView {
        @AuraEnabled public String certName;
        @AuraEnabled public Integer passingScore;
        @AuraEnabled public Boolean passingEstimated;
        @AuraEnabled public List<TrendAttemptView> attempts = new List<TrendAttemptView>();
        @AuraEnabled public List<TrendSectionView> sections = new List<TrendSectionView>();
        @AuraEnabled public String practiceSinceLabel; // column heading, e.g. "Practice since Dec 2, 2026"
        @AuraEnabled public String gapNote;
    }

    /** Practice this many points above the real exam score in a section flags a likely realism gap. */
    public static final Integer BIG_GAP_POINTS = 15;
    /** Fewer practice answers than this in a section: no gap is shown (too little evidence). */
    public static final Integer GAP_MIN_ANSWERS = 5;

    private static String practiceText(CertStudyService.PracticeCell c) {
        return c.answered == 0 ? '-' : c.pct() + '% (' + c.answered + ')';
    }

    /** How each section moved across the learner's saved attempts at one exam (oldest first). */
    @AuraEnabled
    public static TrendView getScoreTrend(String certCode) {
        try {
            CertStudyService.Trend t = CertStudyService.scoreTrend(UserInfo.getUserId(), certCode);
            TrendView v = new TrendView();
            v.certName = t.certName;
            v.passingScore = t.passingScore;
            v.passingEstimated = t.passingEstimated;
            Integer n = 0;
            for (CertStudyService.TrendAttempt a : t.attempts) {
                n++;
                TrendAttemptView av = new TrendAttemptView();
                av.id = String.valueOf(a.id);
                av.label = 'Attempt ' + n + (a.takenOn == null ? '' : ' (' + dateLabel(a.takenOn) + ')');
                av.status = a.status;
                v.attempts.add(av);
            }
            for (CertStudyService.TrendSection s : t.sections) {
                TrendSectionView sv = new TrendSectionView();
                sv.name = s.name;
                for (Integer i = 0; i < s.pcts.size(); i++) {
                    TrendCellView c = new TrendCellView();
                    c.key = s.name + '-' + i;
                    c.text = s.pcts[i] == null ? '-' : s.pcts[i].setScale(0, RoundingMode.HALF_UP) + '%';
                    c.belowPass = s.pcts[i] != null && s.pcts[i] < t.passingScore;
                    sv.cells.add(c);
                }
                if (s.change == null) {
                    sv.direction = 'none';
                    sv.changeText = '';
                } else if (s.change > 0) {
                    sv.direction = 'up';
                    sv.changeText = '+' + s.change.setScale(0, RoundingMode.HALF_UP) + ' points';
                } else if (s.change < 0) {
                    sv.direction = 'down';
                    sv.changeText = s.change.setScale(0, RoundingMode.HALF_UP) + ' points';
                } else {
                    sv.direction = 'same';
                    sv.changeText = 'no change';
                }
                sv.practiceSinceText = practiceText(s.practiceSince);
                sv.practiceAllText = practiceText(s.practiceAll);
                if (s.latest != null && s.practiceSince.answered >= GAP_MIN_ANSWERS) {
                    Decimal gap = s.practiceSince.pct() - s.latest;
                    Integer g = gap.setScale(0, RoundingMode.HALF_UP).intValue();
                    sv.gapText = (g > 0 ? '+' : '') + g + ' points';
                    sv.bigGap = g >= BIG_GAP_POINTS;
                } else {
                    sv.gapText = '';
                }
                v.sections.add(sv);
            }
            v.practiceSinceLabel = t.practiceSince == null ? 'Practice' : 'Practice since ' + dateLabel(t.practiceSince);
            v.gapNote = 'Gap = practice since your latest attempt minus that attempt\'s score (shown once you have '
                + GAP_MIN_ANSWERS + '+ practice answers in a section). Practice ' + BIG_GAP_POINTS
                + '+ points above the real exam means practice is easier than the exam there: use Test mode and read each question literally.';
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    public class ReminderView {
        @AuraEnabled public Boolean emailEnabled;
        @AuraEnabled public Boolean slackEnabled;
        @AuraEnabled public String cadence;
        @AuraEnabled public String weeklyDay;
        @AuraEnabled public Boolean ramp;
    }

    private static ReminderView toReminderView(CertStudyReminders.Setting s) {
        ReminderView v = new ReminderView();
        v.emailEnabled = s.emailEnabled;
        v.slackEnabled = s.slackEnabled;
        v.cadence = s.cadence;
        v.weeklyDay = s.weeklyDay;
        v.ramp = s.ramp;
        return v;
    }

    @AuraEnabled
    public static ReminderView getReminderSettings() {
        try {
            return toReminderView(CertStudyReminders.getSetting(UserInfo.getUserId()));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    @AuraEnabled
    public static ReminderView saveReminderSettings(Boolean emailEnabled, String cadence, String weeklyDay, Boolean ramp) {
        try {
            return toReminderView(CertStudyReminders.saveSetting(UserInfo.getUserId(), emailEnabled, cadence, weeklyDay, ramp));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    @AuraEnabled
    public static void sendTestReminder() {
        try {
            CertStudyReminders.sendTest(UserInfo.getUserId());
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Saved section scores for a "Not passed" exam, to review or edit. Rows are empty when none were entered. */
    @AuraEnabled
    public static ScorePreviewView getSavedSectionScores(String goalId) {
        try {
            return toScorePreviewView(CertStudyService.savedScores(UserInfo.getUserId(), goalId));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    private static ScorePreviewView toScorePreviewView(CertStudyService.ScorePreview p) {
        ScorePreviewView v = new ScorePreviewView();
        v.certName = p.certName;
        v.passingScore = p.passingScore;
        v.passingEstimated = p.passingEstimated;
        v.domains = p.domains;
        for (CertStudyService.ScoreRow r : p.rows) {
            ScoreRowView rv = new ScoreRowView();
            rv.name = r.name;
            rv.pct = r.pct;
            rv.domain = r.domain;
            v.rows.add(rv);
        }
        return v;
    }

    /** Read pasted exam results and suggest which app section each line belongs to. Nothing is saved. */
    @AuraEnabled
    public static ScorePreviewView previewSectionScores(String goalId, String text) {
        try {
            return toScorePreviewView(CertStudyService.previewScores(UserInfo.getUserId(), goalId, text));
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Save the confirmed rows (JSON list of {name, pct, domain}). Returns a one-line summary. */
    @AuraEnabled
    public static String saveSectionScores(String goalId, String rowsJson) {
        try {
            List<CertStudyService.ScoreRow> rows = new List<CertStudyService.ScoreRow>();
            if (String.isNotBlank(rowsJson)) {
                for (Object o : (List<Object>) JSON.deserializeUntyped(rowsJson)) {
                    Map<String, Object> m = (Map<String, Object>) o;
                    CertStudyService.ScoreRow r = new CertStudyService.ScoreRow();
                    r.name = (String) m.get('name');
                    r.pct = m.get('pct') == null ? null : Decimal.valueOf(String.valueOf(m.get('pct')));
                    r.domain = (String) m.get('domain');
                    rows.add(r);
                }
            }
            return CertStudyService.saveScores(UserInfo.getUserId(), goalId, rows);
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Certs whose practice focus currently comes from exam results (until the learner passes). */
    @AuraEnabled
    public static List<ExamFocusView> getExamFocus() {
        try {
            List<ExamFocusView> out = new List<ExamFocusView>();
            for (CertStudyService.ExamFocusRow r : CertStudyService.examFocusRows(UserInfo.getUserId())) {
                ExamFocusView v = new ExamFocusView();
                v.certCode = r.certCode;
                v.certName = r.certName;
                v.recordedLabel = r.recordedOn == null ? null
                    : DateTime.newInstance(r.recordedOn, Time.newInstance(12, 0, 0, 0)).format('MMM d, yyyy');
                out.add(v);
            }
            return out;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Cert codes the learner has answered before (Practice or Test) or entered exam results for: where weak-area focus can apply. */
    @AuraEnabled
    public static List<String> getFocusableCerts() {
        try {
            Set<String> set1 = new Set<String>(CertStudyService.answeredCertCodes(CertStudyService.resolveUserKey(null)));
            for (CertStudyService.ExamFocusRow r : CertStudyService.examFocusRows(UserInfo.getUserId())) set1.add(r.certCode);
            List<String> codes = new List<String>(set1);
            codes.sort();
            return codes;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    public class LastSelectionView {
        @AuraEnabled public String mode;
        @AuraEnabled public List<String> certCodes = new List<String>();
        @AuraEnabled public String timerMode;
        @AuraEnabled public Integer minDifficulty = 1;
    }

    /** The certs, mode and options of the learner's most recent session (empty certCodes if none). */
    @AuraEnabled
    public static LastSelectionView getLastSelection() {
        try {
            CertStudyService.LastSelection l = CertStudyService.lastSelection(CertStudyService.resolveUserKey(null));
            LastSelectionView v = new LastSelectionView();
            v.mode = l.mode;
            v.certCodes = l.certCodes;
            v.timerMode = l.timerMode;
            v.minDifficulty = l.minDifficulty;
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Mark or unmark a cert as earned for the current learner; returns the updated list of earned codes. */
    @AuraEnabled
    public static List<String> setCertEarned(String certCode, Boolean earned) {
        try {
            return CertStudyService.setEarned(UserInfo.getUserId(), certCode, earned);
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Report a problem with a question the current learner was served. */
    @AuraEnabled
    public static void reportQuestion(String questionId, String issueType, String comment) {
        try {
            CertStudyService.reportQuestion(UserInfo.getUserId(), questionId, issueType, comment);
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Send a study resource or a suggestion for admin review. */
    @AuraEnabled
    public static void submitContribution(String kind, String certCode, String title, String url, String details) {
        try {
            CertStudyService.submitContribution(UserInfo.getUserId(), kind, certCode, title, url, details);
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Resume point on page load: the active session and its current question, if any. */
    @AuraEnabled
    public static SessionView getActiveSession() {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            SessionView v = new SessionView();
            if (s == null) return v;
            fillSession(v, s, false);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /**
     * prereqAnswersJson: {"CODE": true/false, ...} answers collected from earlier prompts.
     * minDifficulty: 1-5, only questions at or above it are served; null means 1.
     * focusWeakAreas: weight questions toward the learner's weaker sections (only for certs they have answered before).
     */
    @AuraEnabled
    public static SessionView startPractice(
        List<String> certCodes, String prereqAnswersJson, Integer minDifficulty, Boolean focusWeakAreas
    ) {
        try {
            Map<String, Boolean> answers = new Map<String, Boolean>();
            if (String.isNotBlank(prereqAnswersJson)) {
                Map<String, Object> raw = (Map<String, Object>) JSON.deserializeUntyped(prereqAnswersJson);
                for (String k : raw.keySet()) answers.put(k.toUpperCase(), raw.get(k) == true);
            }
            CertStudyService.StartOutcome res = CertStudyService.startSessionCore(
                CertStudyService.resolveUserKey(null), certCodes, answers, minDifficulty, focusWeakAreas
            );
            SessionView v = new SessionView();
            if (res.error != null) {
                v.error = res.error;
                return v;
            }
            if (res.pendingCode != null) {
                v.pendingCode = res.pendingCode;
                v.pendingCertName = res.pendingCertName;
                v.pendingPrereqNames = res.pendingPrereqNames;
                return v;
            }
            fillSession(v, res.session, true);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /**
     * "Check again" while waiting for a question: clears the failure cooldown and any stalled
     * generation lock for the session's certs, requests a fresh top-up, and returns the session.
     */
    @AuraEnabled
    public static SessionView retryGeneration() {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            SessionView v = new SessionView();
            if (s == null) return v;
            CertStudyService.kickGeneration(CertStudyService.sessionCodes(s));
            fillSession(v, s, true);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Current unanswered question, or claims the next one. question == null means still generating. */
    @AuraEnabled
    public static SessionView nextQuestion() {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            SessionView v = new SessionView();
            if (s == null) return v;
            fillSession(v, s, true);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    @AuraEnabled
    public static GradeView submitAnswer(List<String> letters, String confidence) {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            GradeView g = new GradeView();
            if (s == null) {
                g.status = 'noSession';
                return g;
            }
            List<String> chosen = new List<String>();
            for (String l : letters == null ? new List<String>() : letters) {
                if (String.isNotBlank(l)) chosen.add(l.trim().toUpperCase());
            }
            chosen.sort();
            CertStudyService.GradeOutcome res = CertStudyService.gradeCore(s, chosen, false, confidence, false);
            g.status = res.status;
            g.isCorrect = res.isCorrect;
            g.chosen = res.chosen;
            g.correctKeys = res.correct;
            g.answered = res.answered;
            g.correct = res.right;
            if (res.status == 'ok') {
                g.question = toView(res.question, res.answered, new Set<String>(res.chosen), true);
                Boolean anyExplanation = false;
                for (OptionView o : g.question.options) {
                    if (String.isNotBlank(o.explanation)) anyExplanation = true;
                }
                if (!anyExplanation) g.rawFeedback = res.question.Feedback_MD__c;
            }
            return g;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    @AuraEnabled
    public static SummaryView getSummary(Boolean endSession) {
        try {
            SummaryView v = new SummaryView();
            Study_Session__c s = CertStudyService.latestSession(CertStudyService.resolveUserKey(null));
            if (s == null) return v;
            if (CertStudyService.isTest(s) && s.Status__c == CertStudyService.ACTIVE) {
                v.error = 'Results are shown when the test ends.';
                return v;
            }
            CertStudyService.SummaryData d = CertStudyService.summaryCore(s, endSession == true);
            return toSummaryView(d);
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    private static SummaryView toSummaryView(CertStudyService.SummaryData d) {
        {
            SummaryView v = new SummaryView();
            v.hasSession = true;
            v.sessionActive = d.session.Status__c == CertStudyService.ACTIVE;
            v.answered = d.answered;
            v.correct = d.right;
            v.pct = CertStudyService.pct(d.right, d.answered);
            for (CertStudyService.AreaStat st : d.areas) {
                AreaView a = new AreaView();
                a.label = st.certName + (String.isBlank(st.domain) ? '' : ' / ' + st.domain);
                a.correct = st.right;
                a.total = st.total;
                a.pct = st.pct();
                v.areas.add(a);
            }
            for (Answer__c a : d.missed) v.missed.add(toMissed(a));
            CertStudyService.Insights ins = CertStudyService.insights(null, d.session.Id);
            v.traps = toTrapViews(ins.traps);
            v.confidence = toConfidenceViews(ins.confidence);
            Set<String> weak = new Set<String>();
            for (CertStudyService.AreaStat st : d.areas) {
                if (st.total > 0 && st.pct() < WEAK_SECTION_PCT && !String.isBlank(st.domain)) weak.add(st.domain);
            }
            v.studyLinks = suggestLinks(CertStudyService.certIdsForSession(d.session), weak);
            return v;
        }
    }

    /** Below this score an exam section counts as weak, so its tagged study links come first. */
    private static final Integer WEAK_SECTION_PCT = 70;

    /** Picks study links for the session's certs and remembers them in the learner's running list. */
    private static List<StudyLinkView> suggestLinks(Set<Id> certIds, Set<String> weakSections) {
        List<StudyLinkView> out = new List<StudyLinkView>();
        try {
            List<Study_Link__c> links = CertStudyService.studyLinksFor(certIds, weakSections);
            CertStudyService.recordSuggestedLinks(UserInfo.getUserId(), links);
            for (Study_Link__c l : links) {
                StudyLinkView sv = new StudyLinkView();
                sv.title = l.Title__c;
                sv.url = l.URL__c;
                sv.linkType = l.Link_Type__c;
                sv.certName = l.Cert__r == null ? null : l.Cert__r.Name;
                out.add(sv);
            }
        } catch (Exception e) {
            // Study links are a nice-to-have; never let them break the results screen.
            System.debug(LoggingLevel.WARN, 'Study links skipped: ' + e.getMessage());
        }
        return out;
    }

    // --------------------------------------------------------------- history

    /** The learner's sessions and tests, plus all-time weakest areas. */
    @AuraEnabled
    public static HistoryView getHistory() {
        try {
            String key = CertStudyService.resolveUserKey(null);
            HistoryView h = new HistoryView();
            Integer maxSessions = HISTORY_SESSIONS;
            List<Study_Session__c> sessions = [
                SELECT Id, Mode__c, Status__c, Started_At__c, Cert_Codes__c, Question_Target__c, Unscored_Positions__c, Completed_At__c
                FROM Study_Session__c WHERE User_Key__c = :key
                ORDER BY Started_At__c DESC LIMIT :maxSessions
            ];
            Map<Id, Integer> totals = new Map<Id, Integer>();
            Map<Id, Integer> rights = new Map<Id, Integer>();
            for (AggregateResult ar : [
                SELECT Study_Session__c sid, COUNT(Id) n FROM Answer__c
                WHERE Study_Session__c IN :sessions GROUP BY Study_Session__c
            ]) totals.put((Id) ar.get('sid'), (Integer) ar.get('n'));
            for (AggregateResult ar : [
                SELECT Study_Session__c sid, COUNT(Id) n FROM Answer__c
                WHERE Study_Session__c IN :sessions AND Is_Correct__c = true GROUP BY Study_Session__c
            ]) rights.put((Id) ar.get('sid'), (Integer) ar.get('n'));
            // Tests: unscored questions never count toward the score.
            Map<Id, Integer> scoredRights = new Map<Id, Integer>();
            for (AggregateResult ar : [
                SELECT Study_Session__c sid, COUNT(Id) n FROM Answer__c
                WHERE Study_Session__c IN :sessions AND Is_Correct__c = true AND Is_Unscored__c = false
                GROUP BY Study_Session__c
            ]) scoredRights.put((Id) ar.get('sid'), (Integer) ar.get('n'));

            Set<Id> certIds = new Set<Id>();
            for (Study_Session__c s : sessions) certIds.addAll(idsIn(s.Cert_Codes__c));
            Map<Id, Cert__c> certs = new Map<Id, Cert__c>([
                SELECT Id, Name, Passing_Score__c FROM Cert__c WHERE Id IN :certIds
            ]);

            for (Study_Session__c s : sessions) {
                Integer answered = totals.containsKey(s.Id) ? totals.get(s.Id) : 0;
                Boolean active = s.Status__c == CertStudyService.ACTIVE;
                Boolean isTest = CertStudyService.isTest(s);
                if (answered == 0 && !active && !isTest) continue; // empty practice sessions are noise
                HistorySession hs = new HistorySession();
                hs.id = s.Id;
                hs.isTest = isTest;
                hs.startedAt = s.Started_At__c;
                hs.active = active;
                hs.answered = answered;
                hs.correct = rights.containsKey(s.Id) ? rights.get(s.Id) : 0;
                hs.pct = CertStudyService.pct(hs.correct, hs.answered);
                List<String> names = new List<String>();
                Decimal passing = null;
                for (Id cid : idsIn(s.Cert_Codes__c)) {
                    if (certs.containsKey(cid)) {
                        names.add(certs.get(cid).Name);
                        passing = certs.get(cid).Passing_Score__c;
                    }
                }
                names.sort();
                hs.certNames = String.join(names, ', ');
                if (isTest) {
                    Integer delivered = s.Question_Target__c == null ? answered : s.Question_Target__c.intValue();
                    Integer scoredTarget = delivered - Math.min(CertStudyService.unscoredCount(s), delivered);
                    hs.target = active ? delivered : scoredTarget;
                    hs.correct = scoredRights.containsKey(s.Id) ? scoredRights.get(s.Id) : 0;
                    hs.officialPct = CertStudyService.pct(hs.correct, scoredTarget > 0 ? scoredTarget : hs.answered);
                    Integer passMark = passing == null ? CertStudyService.DEFAULT_PASSING_SCORE : passing.intValue();
                    hs.passed = hs.officialPct >= passMark;
                    hs.completed = !active;
                    if (hs.completed) {
                        h.testsTaken++;
                        if (hs.passed) h.testsPassed++;
                    }
                }
                h.sessions.add(hs);
            }
            h.sessionsCount = h.sessions.size();

            // all-time by cert / section
            Map<String, HistoryArea> areas = new Map<String, HistoryArea>();
            for (AggregateResult ar : [
                SELECT Question__r.Cert__r.Name cn, Question__r.Domain__c dn, COUNT(Id) n FROM Answer__c
                WHERE Study_Session__r.User_Key__c = :key
                GROUP BY Question__r.Cert__r.Name, Question__r.Domain__c
            ]) {
                HistoryArea a = new HistoryArea();
                String cn = (String) ar.get('cn');
                String dn = (String) ar.get('dn');
                a.label = cn + (String.isBlank(dn) ? '' : ' / ' + dn);
                a.total = (Integer) ar.get('n');
                a.correct = 0;
                areas.put(cn + '|' + dn, a);
                h.totalAnswered += a.total;
            }
            for (AggregateResult ar : [
                SELECT Question__r.Cert__r.Name cn, Question__r.Domain__c dn, COUNT(Id) n FROM Answer__c
                WHERE Study_Session__r.User_Key__c = :key AND Is_Correct__c = true
                GROUP BY Question__r.Cert__r.Name, Question__r.Domain__c
            ]) {
                HistoryArea a = areas.get((String) ar.get('cn') + '|' + (String) ar.get('dn'));
                if (a != null) a.correct = (Integer) ar.get('n');
                h.totalCorrect += (Integer) ar.get('n');
            }
            h.overallPct = CertStudyService.pct(h.totalCorrect, h.totalAnswered);
            Map<String, HistoryArea> sorted = new Map<String, HistoryArea>();
            for (String k : areas.keySet()) {
                HistoryArea a = areas.get(k);
                if (a.total < WEAK_AREA_MIN_ANSWERS) continue;
                a.pct = CertStudyService.pct(a.correct, a.total);
                // weakest first; among equals, the one with more evidence first
                sorted.put(String.valueOf(a.pct).leftPad(3, '0') + '|' + String.valueOf(100000 - a.total).leftPad(6, '0') + '|' + k, a);
            }
            List<String> keys = new List<String>(sorted.keySet());
            keys.sort();
            for (String k : keys) {
                if (h.weakAreas.size() >= WEAK_AREAS_SHOWN) break;
                h.weakAreas.add(sorted.get(k));
            }
            CertStudyService.Insights ins = CertStudyService.insights(key, null);
            h.typedMisses = ins.typedMisses;
            h.traps = toTrapViews(ins.traps);
            h.confidence = toConfidenceViews(ins.confidence);
            for (Answer__c a : ins.sureWrong) h.sureWrong.add(toMissed(a));
            for (User_Study_Link__c u : CertStudyService.suggestedLinksFor(UserInfo.getUserId())) {
                StudyLinkView sv = new StudyLinkView();
                sv.title = u.Study_Link__r.Title__c;
                sv.url = u.Study_Link__r.URL__c;
                sv.linkType = u.Study_Link__r.Link_Type__c;
                sv.certName = u.Study_Link__r.Cert__r == null ? null : u.Study_Link__r.Cert__r.Name;
                sv.firstSuggested = u.First_Suggested_At__c;
                sv.lastSuggested = u.Last_Suggested_At__c;
                h.suggestedLinks.add(sv);
            }
            return h;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Re-opens one of the learner's own past sessions (practice summary or test result). */
    @AuraEnabled
    public static DetailView getSessionDetail(Id sessionId) {
        try {
            String key = CertStudyService.resolveUserKey(null);
            DetailView d = new DetailView();
            List<Study_Session__c> rows = [
                SELECT Id, Cert_Codes__c, Status__c, Started_At__c, Mode__c, Question_Target__c, Unscored_Positions__c, Timer_Mode__c,
                    Time_Limit_Min__c, Elapsed_Seconds__c, Resumed_At__c, Paused__c, Completed_At__c
                FROM Study_Session__c WHERE Id = :sessionId AND User_Key__c = :key
            ];
            if (rows.isEmpty()) {
                d.error = 'That session was not found.';
                return d;
            }
            Study_Session__c s = rows[0];
            if (CertStudyService.isTest(s)) {
                if (s.Status__c == CertStudyService.ACTIVE) {
                    d.error = 'This test is still in progress -- results appear when it ends.';
                    return d;
                }
                d.test = toResultView(CertStudyService.testResult(s));
            } else {
                d.practice = toSummaryView(CertStudyService.summaryCore(s, false));
            }
            return d;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    private static Set<Id> idsIn(String delimited) {
        Set<Id> out = new Set<Id>();
        if (String.isBlank(delimited)) return out;
        for (String part : delimited.split(';')) {
            if (String.isNotBlank(part)) {
                try {
                    out.add(Id.valueOf(part.trim()));
                } catch (Exception e) {
                    continue; // legacy rows that stored names
                }
            }
        }
        return out;
    }

    // ------------------------------------------------------------- test mode

    @AuraEnabled
    public static SessionView startTest(String certCode, Boolean strictTimer) {
        try {
            CertStudyService.StartOutcome res = CertStudyService.startTestCore(
                CertStudyService.resolveUserKey(null), certCode, strictTimer
            );
            SessionView v = new SessionView();
            if (res.error != null) {
                v.error = res.error;
                return v;
            }
            fillSession(v, res.session, true);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Records the answer without revealing correctness; returns the next question, or the result when done. */
    @AuraEnabled
    public static SessionView submitTestAnswer(List<String> letters, Boolean markForReview) {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            SessionView v = new SessionView();
            if (s == null || !CertStudyService.isTest(s)) return v;
            if (!CertStudyService.isTimeUp(s)) {
                List<String> chosen = new List<String>();
                for (String l : letters == null ? new List<String>() : letters) {
                    if (String.isNotBlank(l)) chosen.add(l.trim().toUpperCase());
                }
                chosen.sort();
                CertStudyService.GradeOutcome g = CertStudyService.gradeCore(s, chosen, false, null, markForReview == true);
                if (g.status == 'invalid') v.error = 'Please pick the required number of options.';
            }
            fillSession(v, s, true);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    @AuraEnabled
    public static SessionView pauseTest() {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            SessionView v = new SessionView();
            if (s == null || !CertStudyService.isTest(s)) return v;
            CertStudyService.pauseTest(s);
            fillSession(v, s, false);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    @AuraEnabled
    public static SessionView resumeTest() {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            SessionView v = new SessionView();
            if (s == null || !CertStudyService.isTest(s)) return v;
            CertStudyService.resumeTest(s);
            fillSession(v, s, true);
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Learner ends the test (early or when the strict timer hits zero). */
    @AuraEnabled
    public static SessionView finishTest() {
        try {
            Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
            SessionView v = new SessionView();
            if (s == null || !CertStudyService.isTest(s)) return v;
            v.isTest = true;
            v.testResult = toResultView(CertStudyService.finishTest(s, CertStudyService.isTimeUp(s)));
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    // --------------------------------------------------------------- helpers

    private static void fillSession(SessionView v, Study_Session__c s, Boolean claimIfNeeded) {
        v.hasActiveSession = true;
        // Counted in the without-sharing service: external users can't see Answer__c rows directly.
        Integer[] counts = CertStudyService.answerCounts(s.Id);
        v.answered = counts[0];
        v.correct = counts[1];
        if (CertStudyService.isTest(s)) {
            fillTest(v, s);
            return;
        }
        Set<String> codes = CertStudyService.sessionCodes(s);
        v.focusNote = CertStudyService.focusNote(s);
        for (Cert__c c : [
            SELECT Name, Is_Aggregate__c, Num_Questions__c, Duration_Min__c, Passing_Score__c, Domains_JSON__c
            FROM Cert__c WHERE Cert_Code__c IN :codes ORDER BY Name
        ]) {
            CertOverview o = new CertOverview();
            o.name = c.Name;
            o.isAggregate = c.Is_Aggregate__c;
            o.numQuestions = c.Num_Questions__c == null ? null : c.Num_Questions__c.intValue();
            o.durationMin = c.Duration_Min__c == null ? null : c.Duration_Min__c.intValue();
            o.passingScore = c.Passing_Score__c == null ? null : c.Passing_Score__c.intValue();
            List<String> doms = new List<String>();
            for (Map<String, Object> d : CertStudyGenerator.domains(c)) {
                doms.add(String.valueOf(d.get('name')) + (d.get('weight_pct') != null ? ' (' + String.valueOf(d.get('weight_pct')) + '%)' : ''));
            }
            o.domains = String.join(doms, ' · ');
            v.certs.add(o);
        }
        Question__c q = claimIfNeeded ? CertStudyService.nextQuestionRecord(s) : currentOnly(s.Id);
        if (q != null) v.question = toView(q, v.answered + 1, new Set<String>(), false);
        else v.waitMessage = CertStudyService.waitMessage(codes);
    }

    private static void fillTest(SessionView v, Study_Session__c s) {
        v.isTest = true;
        v.correct = null; // never reveal the running score during a test
        v.strictTimer = s.Timer_Mode__c == 'Strict';
        v.timeLimitMin = s.Time_Limit_Min__c == null ? null : s.Time_Limit_Min__c.intValue();
        v.questionTarget = s.Question_Target__c == null ? null : s.Question_Target__c.intValue();
        Boolean timeUp = CertStudyService.isTimeUp(s);
        if (timeUp) {
            v.hasActiveSession = false;
            v.testResult = toResultView(CertStudyService.finishTest(s, timeUp));
            return;
        }
        v.allAnswered = v.questionTarget != null && v.answered >= v.questionTarget;
        Set<String> testCodes = CertStudyService.sessionCodes(s);
        for (Cert__c c : [
            SELECT Name, Is_Aggregate__c, Num_Questions__c, Duration_Min__c, Passing_Score__c, Domains_JSON__c
            FROM Cert__c WHERE Cert_Code__c IN :testCodes
        ]) {
            CertOverview o = new CertOverview();
            o.name = c.Name;
            o.isAggregate = c.Is_Aggregate__c;
            o.numQuestions = v.questionTarget;
            o.durationMin = v.timeLimitMin;
            o.passingScore = c.Passing_Score__c == null ? null : c.Passing_Score__c.intValue();
            v.certs.add(o);
        }
        v.isPaused = s.Paused__c == true;
        if (v.allAnswered && !v.isPaused) {
            // Like the real exam: after the last question comes the review screen; the learner finishes from there.
            fillReview(v, s);
            return;
        }
        Question__c q = CertStudyService.testQuestion(s, v.answered);
        if (q != null) {
            v.question = toView(q, v.answered + 1, new Set<String>(), false);
            v.question.difficulty = null; // the real exam shows no difficulty
        } else {
            v.waitMessage = CertStudyService.waitMessage(testCodes);
        }
        v.elapsedSeconds = CertStudyService.elapsedSeconds(s);
        v.clockRunning = s.Resumed_At__c != null;
        v.markedCount = CertStudyService.markedCount(s.Id); // without sharing: external users can't read Answer__c
    }

    private static void fillReview(SessionView v, Study_Session__c s) {
        CertStudyService.runClockForReview(s);
        v.reviewMode = true;
        v.markedCount = 0;
        for (CertStudyService.ReviewItem r : CertStudyService.testReview(s)) {
            ReviewItemView rv = new ReviewItemView();
            rv.answerId = String.valueOf(r.answerId);
            rv.position = r.position;
            rv.answer = r.answer;
            rv.marked = r.marked;
            rv.preview = r.preview;
            if (r.marked) v.markedCount++;
            v.review.add(rv);
        }
        v.elapsedSeconds = CertStudyService.elapsedSeconds(s);
        v.clockRunning = s.Resumed_At__c != null;
    }

    private static Study_Session__c activeTest() {
        Study_Session__c s = CertStudyService.activeSession(CertStudyService.resolveUserKey(null));
        return s != null && CertStudyService.isTest(s) ? s : null;
    }

    /** The review screen: every answered question with its answer and mark. Available any time during a test. */
    @AuraEnabled
    public static SessionView getTestReview() {
        try {
            Study_Session__c s = activeTest();
            SessionView v = new SessionView();
            if (s == null) return v;
            fillSession(v, s, false);
            if (v.testResult == null && !v.reviewMode) {
                v.question = null;
                fillReview(v, s);
            }
            return v;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Opens one answered test question from the review screen, with the learner's current answer. */
    @AuraEnabled
    public static ReviewQuestionView getReviewQuestion(String answerId) {
        try {
            Study_Session__c s = activeTest();
            ReviewQuestionView r = new ReviewQuestionView();
            if (s == null) return r;
            Answer__c a = CertStudyService.reviewAnswer(s, answerId);
            Integer position = 0;
            for (CertStudyService.ReviewItem item : CertStudyService.testReview(s)) {
                if (item.answerId == a.Id) position = item.position;
            }
            r.answerId = String.valueOf(a.Id);
            r.position = position;
            r.question = toView(a.Question__r, position, new Set<String>(), false);
            r.question.difficulty = null;
            r.chosen = String.isBlank(a.User_Answer__c) ? new List<String>() : a.User_Answer__c.split(',');
            r.marked = a.Marked_For_Review__c == true;
            r.elapsedSeconds = CertStudyService.elapsedSeconds(s);
            r.clockRunning = s.Resumed_At__c != null;
            return r;
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    /** Saves a changed answer and/or mark from the review screen and returns the updated review screen. */
    @AuraEnabled
    public static SessionView saveReviewAnswer(String answerId, List<String> letters, Boolean marked) {
        try {
            Study_Session__c s = activeTest();
            SessionView v = new SessionView();
            if (s == null) return v;
            List<String> chosen = new List<String>();
            for (String l : letters == null ? new List<String>() : letters) {
                if (String.isNotBlank(l)) chosen.add(l.trim().toUpperCase());
            }
            if (!CertStudyService.isTimeUp(s)) CertStudyService.changeTestAnswer(s, answerId, chosen, marked);
            return getTestReview();
        } catch (Exception e) {
            throw wrap(e);
        }
    }

    private static TestResultView toResultView(CertStudyService.TestResult r) {
        TestResultView t = new TestResultView();
        t.certName = r.cert == null ? '' : r.cert.Name;
        t.passed = r.passed;
        t.officialPct = r.officialPct;
        t.passing = r.passing;
        t.passingEstimated = r.passingEstimated;
        t.correct = r.correct;
        t.target = r.target;
        t.scoredTarget = r.scoredTarget;
        t.unscoredCount = r.unscoredCount;
        t.answered = r.answered;
        t.unanswered = r.unanswered;
        t.answeredPct = r.answeredPct;
        t.answeredLikelyPass = r.answeredLikelyPass;
        t.incomplete = r.incomplete;
        t.timedOut = r.timedOut;
        t.elapsedSeconds = r.elapsedSeconds;
        t.limitMin = r.limitMin;
        t.strictTimer = r.strictTimer;
        for (CertStudyService.DomainResult d : r.domains) {
            DomainView dv = new DomainView();
            dv.name = d.name;
            dv.weight = d.weight;
            dv.quota = d.quota;
            dv.answered = d.answered;
            dv.correct = d.correct;
            dv.pct = d.pctOfAnswered();
            dv.likelyPass = d.answered > 0 && dv.pct >= r.passing;
            t.domains.add(dv);
        }
        t.recommendations = r.recommendations;
        for (Answer__c a : r.missed) t.missed.add(toMissed(a));
        Set<String> weak = new Set<String>();
        for (DomainView dv : t.domains) if (dv.answered > 0 && dv.likelyPass != true) weak.add(dv.name);
        Set<Id> certIds = new Set<Id>();
        if (r.cert != null && r.cert.Id != null) certIds.add(r.cert.Id);
        t.studyLinks = suggestLinks(certIds, weak);
        return t;
    }

    private static Question__c currentOnly(Id sessionId) {
        List<Question__c> rows = [
            SELECT Id, Stem__c, Options_JSON__c, Correct_JSON__c, Feedback_MD__c, Domain__c,
                Difficulty__c, Format__c, Cert__c, Cert__r.Name
            FROM Question__c
            WHERE Study_Session__c = :sessionId AND Status__c = 'Served'
            ORDER BY Served_At__c DESC LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    /** revealAnswers=false never sends correct flags or explanations to the browser. */
    private static QuestionView toView(Question__c q, Integer questionNumber, Set<String> chosen, Boolean revealAnswers) {
        QuestionView v = new QuestionView();
        v.id = q.Id;
        v.questionNumber = questionNumber;
        v.certName = q.Cert__r.Name;
        v.domain = q.Domain__c;
        v.difficulty = q.Difficulty__c == null ? null : q.Difficulty__c.intValue();
        v.stem = q.Stem__c;
        List<String> correct = CertStudyService.correctKeys(q);
        v.chooseCount = correct.size();
        Map<String, String> explanations = revealAnswers ? splitFeedback(q.Feedback_MD__c) : new Map<String, String>();
        if (revealAnswers) v.readLiterally = CertStudyGenerator.readLiterally(q.Feedback_MD__c);
        Set<String> correctSet = new Set<String>(correct);
        for (Map<String, String> o : CertStudyService.options(q)) {
            OptionView ov = new OptionView();
            ov.key = o.get('key');
            ov.text = o.get('text');
            if (revealAnswers) {
                ov.isCorrect = correctSet.contains(ov.key);
                ov.wasChosen = chosen.contains(ov.key);
                ov.explanation = explanations.get(ov.key);
            }
            v.options.add(ov);
        }
        return v;
    }

    /**
     * Feedback_MD__c is built by CertStudyGenerator as blocks of
     * "**A. option text** -- Correct: explanation" separated by blank lines.
     * Returns key -> explanation; empty if the format doesn't match.
     */
    @TestVisible
    private static Map<String, String> splitFeedback(String feedback) {
        Map<String, String> out = new Map<String, String>();
        if (String.isBlank(feedback)) return out;
        Pattern p = Pattern.compile('(?s)^\\*\\*([A-E])\\..*?\\*\\*\\s*--\\s*(?:Correct|Incorrect):\\s*(.*)$');
        for (String block : feedback.split('\n\n')) {
            Matcher m = p.matcher(block.trim());
            if (m.matches()) out.put(m.group(1), m.group(2).trim());
        }
        return out;
    }

    private static String describe(String optionsJson, String correctJson) {
        Question__c tmp = new Question__c(Options_JSON__c = optionsJson, Correct_JSON__c = correctJson);
        Map<String, String> textByKey = new Map<String, String>();
        for (Map<String, String> o : CertStudyService.options(tmp)) textByKey.put(o.get('key'), o.get('text'));
        List<String> parts = new List<String>();
        for (String k : CertStudyService.correctKeys(tmp)) parts.add(k + '. ' + textByKey.get(k));
        return String.join(parts, '; ');
    }

    private static AuraHandledException wrap(Exception e) {
        AuraHandledException ex = new AuraHandledException(e.getMessage());
        ex.setMessage(e.getMessage());
        return ex;
    }
}
