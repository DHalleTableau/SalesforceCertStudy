/**
 * Exam-voice rules and rotating style examples for question generation (v0.16.0).
 * Records live in Exam_Voice__mdt, built from salesforce/data/exam_voice_rules.md and
 * exam_voice_examples.txt by scripts/build_exam_voice_mdt.py. They are read with SOQL,
 * not getAll(), because getAll() cuts long text fields to 255 characters.
 */
public without sharing class CertStudyExamVoice {
    public static final Integer EXAMPLES_PER_PROMPT = 2;

    /** Used only when no active Rules record exists (for example before the records are deployed). */
    public static final String FALLBACK_RULES = String.join(new List<String>{
        'WRITE IN THE VOICE OF A REAL SALESFORCE CERTIFICATION EXAM.',
        '- Stem: a fictional company (Universal Containers, Cloud Kicks, Northern Trail Outfitters) and what it has configured, the requirement or problem, then one standard question sentence naming the role ("Which solution should the administrator recommend?").',
        '- The correct answer is the documented, Salesforce-recommended approach for exactly what the stem asks, judged only by the stated constraints; prefer the simplest sufficient tool and the narrowest access.',
        '- Options use parallel grammar and similar length; the correct option is never the longest. Every option is a real Salesforce feature; each wrong option is wrong for a different reason.',
        '- Positive framing only: never EXCEPT, NOT, all/none of the above or select all that apply.'
    }, '\n');

    @TestVisible
    private static String rulesOverride;
    @TestVisible
    private static List<Example> examplesOverride;
    private static String cachedRules;
    private static String cachedRulesName;
    private static List<Example> cachedExamples;

    public class Example {
        public String name;
        public String style;
        public Integer optionCount;
        public String stem = '';
        public List<String> correct = new List<String>();
        public List<String> wrong = new List<String>();
        public String why = '';
    }

    /** The active Rules body; the highest DeveloperName wins (Rules_v3 beats Rules_v2). */
    public static String rules() {
        if (rulesOverride != null) return rulesOverride;
        if (cachedRules == null) {
            String best;
            String bestName;
            for (Exam_Voice__mdt r : [
                SELECT DeveloperName, Body__c FROM Exam_Voice__mdt WHERE Kind__c = 'Rules' AND Active__c = true
            ]) {
                if (String.isBlank(r.Body__c)) continue;
                if (bestName == null || r.DeveloperName > bestName) {
                    bestName = r.DeveloperName;
                    best = r.Body__c;
                }
            }
            cachedRules = best == null ? FALLBACK_RULES : best;
            cachedRulesName = best == null ? 'fallback' : bestName;
        }
        return cachedRules;
    }

    /** DeveloperName of the rules in use ("override" in tests, "fallback" without records). */
    public static String rulesVersion() {
        if (rulesOverride != null) return 'override';
        rules();
        return cachedRulesName;
    }

    public static List<Example> examples() {
        if (examplesOverride != null) return examplesOverride;
        if (cachedExamples == null) {
            cachedExamples = new List<Example>();
            for (Exam_Voice__mdt r : [
                SELECT DeveloperName, Body__c, Style_Tag__c, Option_Count__c
                FROM Exam_Voice__mdt WHERE Kind__c = 'Example' AND Active__c = true
            ]) {
                Example e = parse(r.Body__c);
                if (e == null) continue;
                e.name = r.DeveloperName;
                e.style = r.Style_Tag__c;
                e.optionCount = r.Option_Count__c == null ? e.correct.size() + e.wrong.size() : r.Option_Count__c.intValue();
                cachedExamples.add(e);
            }
        }
        return cachedExamples;
    }

    /**
     * Body format: stem lines (an exhibit inside ``` fences may hold any text), then option lines
     * ("+ " correct, "- " wrong), then "Why: ". Returns null without a stem, a correct and a wrong option.
     */
    public static Example parse(String body) {
        if (String.isBlank(body)) return null;
        Example e = new Example();
        List<String> stemLines = new List<String>();
        Boolean inFence = false;
        for (String line : body.split('\n')) {
            String t = line.replace('\r', '');
            if (t.trim().startsWith('```')) {
                inFence = !inFence;
                stemLines.add(t.trim());
                continue;
            }
            if (inFence) {
                stemLines.add(t);
            } else if (t.startsWith('+ ')) {
                e.correct.add(t.substring(2).trim());
            } else if (t.startsWith('- ')) {
                e.wrong.add(t.substring(2).trim());
            } else if (t.startsWith('Why:')) {
                e.why = t.substring(4).trim();
            } else if (e.correct.isEmpty() && e.wrong.isEmpty() && String.isNotBlank(t)) {
                stemLines.add(t.trim());
            }
        }
        e.stem = String.join(stemLines, '\n').trim();
        if (String.isBlank(e.stem) || e.correct.isEmpty() || e.wrong.isEmpty()) return null;
        return e;
    }

    /** Up to n examples: one with the same style first, then others; same option count preferred. */
    public static List<Example> pick(Integer optionCount, String style, Integer n) {
        List<Example> all = examples();
        List<Example> out = new List<Example>();
        Set<String> used = new Set<String>();
        if (all.isEmpty() || n == null || n <= 0) return out;
        List<Example> sameStyle = new List<Example>();
        for (Example e : all) {
            if (e.style == style) sameStyle.add(e);
        }
        Example first = pickOne(sameStyle, optionCount, used);
        if (first != null) {
            out.add(first);
            used.add(first.name);
        }
        while (out.size() < n) {
            Example next = pickOne(all, optionCount, used);
            if (next == null) break;
            out.add(next);
            used.add(next.name);
        }
        return out;
    }

    private static Example pickOne(List<Example> pool, Integer optionCount, Set<String> used) {
        List<Example> matching = new List<Example>();
        List<Example> rest = new List<Example>();
        for (Example e : pool) {
            if (used.contains(e.name)) continue;
            if (e.optionCount == optionCount) matching.add(e);
            else rest.add(e);
        }
        List<Example> source = matching.isEmpty() ? rest : matching;
        if (source.isEmpty()) return null;
        return source[(Integer) Math.floor(Math.random() * source.size())];
    }

    public static List<String> names(List<Example> examples) {
        List<String> out = new List<String>();
        for (Example e : examples == null ? new List<Example>() : examples) out.add(e.name);
        return out;
    }

    /** Prompt text for one example, with its options in a fresh random order. */
    public static String render(Example e, Integer position) {
        List<String> texts = new List<String>();
        List<Boolean> isCorrect = new List<Boolean>();
        for (String c : e.correct) {
            texts.add(c);
            isCorrect.add(true);
        }
        for (String w : e.wrong) {
            texts.add(w);
            isCorrect.add(false);
        }
        for (Integer i = texts.size() - 1; i > 0; i--) {
            Integer j = (Integer) Math.floor(Math.random() * (i + 1));
            String t = texts[i];
            texts[i] = texts[j];
            texts[j] = t;
            Boolean b = isCorrect[i];
            isCorrect[i] = isCorrect[j];
            isCorrect[j] = b;
        }
        List<String> letters = new List<String>{ 'A', 'B', 'C', 'D', 'E' };
        List<String> lines = new List<String>();
        List<String> keys = new List<String>();
        lines.add('Example ' + position + (String.isBlank(e.style) ? '' : ' (' + e.style + ')') + ':');
        lines.add(e.stem);
        for (Integer i = 0; i < texts.size() && i < letters.size(); i++) {
            lines.add(letters[i] + '. ' + texts[i]);
            if (isCorrect[i]) keys.add(letters[i]);
        }
        lines.add('Correct: ' + String.join(keys, ', '));
        if (String.isNotBlank(e.why)) lines.add('Read it literally: ' + e.why);
        return String.join(lines, '\n');
    }
}
