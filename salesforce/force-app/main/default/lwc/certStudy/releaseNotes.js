// "What's new" release log, newest first. Add an entry whenever APP_VERSION in certStudy.js is bumped.
// Keep items short and learner-facing (what changed for them, not how it was built).

// "Coming soon" list shown above the release log. No versions or dates on purpose.
// Learner-facing only; remove an item when it ships (and add it to RELEASES).
export const UPCOMING = [
    'More licensing and formula questions: edition and plan comparison scenarios (which plan solves which problem) and formula and filter logic, for the certifications where they show up on the exam.',
    'Study reminders in Slack (email reminders are available now).',
    'Practice in Slack: run a practice session for one certification right inside Slack.',
    'A personal stats dashboard: your scores over time, by certification and section, and how close you are to passing.',
    'Non-Salesforce certifications, starting with AI certifications that are useful at work.',
    'Logging in with Salesforce single sign-on, instead of waiting for an email code.'
];

export const RELEASES = [
    {
        version: 'v0.16.0',
        date: 'Dec 2026',
        items: [
            'Questions written like the real exam: new questions follow the phrasing, structure and answer style of Salesforce certification exams (a company scenario, what has already been checked, and a standard question such as "What should the administrator check first?"), with every wrong answer a real feature that fails for a specific reason.',
            'More code and configuration questions: about 3 in 10 new questions include an exhibit to read, such as Apex, a formula, a permission table, a prompt template or agent topic settings, shown in a code block.',
            'Read it literally: after you answer, a highlighted note names the words in the question that decide the answer, and why the tempting "what I would really build" option loses on the exam.',
            'Harder questions are double-checked before you see them, so the toughest ones are close calls with one defensible answer, not ambiguous ones. Older questions are being replaced with the new style.',
            'Traps that catch you: when you miss a new-style question, the app notes what kind of wrong answer you picked (for example the "what I would really build" answer, or a heavier tool than needed). My progress and the session summary show your most common traps, and weak-area focus now serves more questions with your top trap.',
            'How sure are you? In Practice, tap Sure, Unsure or Guess (or press 1-3) before submitting. The summary and My progress show how often you are right at each level, and My progress lists the questions you were sure about but got wrong.',
            'Mock tests feel more like the real exam: no difficulty label, Mark for review on any question, and a review screen after the last question (or any time from Review answers) where you can change answers before you finish. The clock keeps running while you review. Tests now use questions of difficulty 2 and up.',
            'Exam vs practice: in My exams, any exam with saved section scores now shows your practice accuracy per section beside your real scores, since your last attempt and all time, with the gap. A big gap means practice is easier than the exam in that section.'
        ]
    },
    {
        version: 'v0.15.0',
        date: 'Nov 30, 2026',
        items: [
            'A tidier home page: choose how to study first, then pick certifications. Practice options (minimum difficulty and weaker-section focus) and filters now fold away, with a one-line summary of what is on. Quick buttons for upcoming exams, your last session, and My exams and reminders sit together above the list.',
            'Compare attempts: if you took an exam more than once and saved your section scores each time, My exams (with Show completed exams ticked) now has a Compare attempts button. It shows every section side by side across attempts, with the latest change in points and scores below the pass mark in red.'
        ]
    },
    {
        version: 'v0.14.3',
        date: 'Nov 16, 2026',
        items: [
            'Study reminders: in My exams, turn on one email digest for all your upcoming exams. Choose daily, weekdays, twice a week or weekly (and the day), and get a reminder every day in the final 7 days before an exam. Each email includes a sample question from your weakest sections, with the answer in small print, and a link back to the app. Use Send me a test reminder to see one now.'
        ]
    },
    {
        version: 'v0.14.2',
        date: 'Nov 16, 2026',
        items: [
            'Exam-matched question formats: new questions now use the answer formats of each real exam, such as pick one of three, pick one of four, or pick two or three. Your existing question pool turns over gradually.',
            'Mock tests are closer to the real thing: they now include 5 extra questions that do not count toward your score (for example 65 questions, 60 scored). You are not told which ones, and every miss still shows in your review.'
        ]
    },
    {
        version: 'v0.14.1',
        date: 'Nov 16, 2026',
        items: [
            'Exam results: the paste box is much taller, so you can see everything you pasted, and it shows how many lines it found.',
            'My exams: the exam pickers now have a search box. Type part of a name or code to find a certification.'
        ]
    },
    {
        version: 'v0.14.0',
        date: 'Nov 13, 2026',
        items: [
            'Study on the go: Cert Study works in your phone\'s browser. Start a session on your laptop and pick it up where you left off on your phone, or the other way around.',
            'Minimum difficulty for practice: choose a level from 1 to 5 and only get questions at that level or harder.',
            'Focus on my weaker sections: for certifications you have practiced or tested before, get more practice questions from the sections you scored lowest in. Practice only, never in tests.',
            'Quick select: a Deselect all button, and Select last session to reselect the certifications from your most recent practice or test.',
            'Upcoming exams: add the certifications you are studying for, with an optional exam date, then use Select upcoming exams to pick them in one click. After your exam date we ask whether you passed.',
            'Exam results: if you did not pass, paste in your section-level scores, check how each line maps to a section, and practice focuses on the sections below the pass mark until you pass. Sections you passed still come up, about half as often.',
            'My exams: completed exams (passed or not) stay on file. Tick Show completed exams to see them, and add or update the section scores for an exam you did not pass at any time, delete a completed record, or add an earlier attempt (such as a past failure) with its date and scores.',
            'Your selections are now kept when you open What\'s new or send a suggestion, then come back.',
            'Retiring exams are hidden by default (untick the box to see them).',
            'A clearer wait when questions are slow: the screen now tells you why, Check again restarts generation right away, and more questions are kept ready so fast answerers wait less. If none are ready, practice can serve a question another learner has already answered (never one you have seen).'
        ]
    },
    {
        version: 'v0.13.0',
        date: 'Nov 5, 2026',
        items: [
            'You now get an email when a problem you reported is fixed or closed, and when a study resource or suggestion you sent is reviewed.'
        ]
    },
    {
        version: 'v0.12.0',
        date: 'Nov 5, 2026',
        items: [
            'Share a study resource: send a link or notes for any certification. Approved resources help write new questions.',
            'Suggest an improvement: tell us what would make Cert Study better.',
            'What\'s new: this page, so you can see what changed in each version and what is coming soon.',
            'Clearer login page: it now explains how to sign up and how to log in with an email code.',
            'Keep studying on Trailhead: official Trailhead prep links after every practice session and test, with links for your weakest sections first. My progress keeps a running list of every link suggested to you.'
        ]
    },
    {
        version: 'v0.11.0',
        date: 'Nov 5, 2026',
        items: [
            'Report a problem with any question (inaccurate, more than one right answer, outdated, unclear, and more), right from the question or its explanation.'
        ]
    },
    {
        version: 'v0.10.0',
        date: 'Nov 4, 2026',
        items: [
            'Retiring exams are labeled with their retirement date and what to take instead, with an option to hide them.',
            'Filter certifications by product area and type.',
            'Prerequisites are shown next to each certification.',
            'Mark certifications you already hold as earned, and hide them from the list.',
            'Suggest next certs: up to five recommendations based on what you have earned.'
        ]
    },
    {
        version: 'v0.9.0',
        date: 'Nov 3, 2026',
        items: [
            'New look: Salesforce-branded banner, version number and contact details.',
            'More reliable question generation when many people practice at once.',
            'A clearer message when you try to log in before signing up.'
        ]
    },
    {
        version: 'v0.8 and earlier',
        date: 'Nov 2, 2026',
        items: [
            'Pilot launch on Experience Cloud: sign up with your @salesforce.com email and log in with an emailed code.',
            'Practice mode with explanations for every option, timed mock tests scored by exam section, and My progress.'
        ]
    }
];
