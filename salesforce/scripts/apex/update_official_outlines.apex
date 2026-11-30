// Compare every cert's exam sections with the official outlines researched Nov 30, 2026
// (data/outlines/batch_*_official.json) and, optionally, apply the differences.
// Run from the salesforce/ folder:
//   sf apex run --file scripts/apex/update_official_outlines.apex --target-org certstudy
// Default is a DRY RUN: it only lists differences in the debug log (look for lines starting DIFF / SAME / SKIP).
//   applySections   = true  -> replace Domains_JSON__c where the sections or weights differ (certs with an outline only)
//   applyExamFormat = true  -> also set Num_Questions__c, Duration_Min__c, Passing_Score__c from the official guide
//   seedMissing     = true  -> for certs with NO outline yet, set sections + exam format from the official guide and mark the
//                              overview as derived, so the AI derivation (which reads our resources and can drift) is skipped
//   purgeOldReady   = true  -> with applySections, delete unclaimed Ready questions tagged with a section name that no longer exists
// Answered questions and history are never touched.
Boolean applySections = true;
Boolean applyExamFormat = true;
Boolean seedMissing = true;
Boolean purgeOldReady = true;

List<String> rows = new List<String>{
    'Salesforce Accredited Agentforce Health Professional@@60@@90@@63@@Discovery::11||Design::42||Implement::42||Deploy::5',
    'Salesforce Certified Agentforce Field Service and Operations Consultant@@60@@105@@63@@Managing Resources::16||Managing Work Orders::23||Managing Scheduling and Optimization::28||Configuring Mobility::10||Managing Inventory::8||Managing Assets::5||Configuring Maintenance Plans::5||Permissions and Sharing::5',
    'Salesforce Certified Agentforce Sales Foundations@@40@@105@@70@@Planning::21||Customer Engagement::15||Deal Management::37||Pipeline Management::12||Forecasting::6||Customer Success::9',
    'Salesforce Certified B2C Commerce Developer@@60@@105@@65@@B2C Commerce Setup::11||Work With a B2C Site::12||Data Management Using Business Manager Usage::24||Application Development::53',
    'Salesforce Certified Data 360 Consultant@@60@@105@@70@@Solution Positioning::14||Data 360 Setup and Administration::13||Data Source Connection and Ingestion::18||Harmonization and Unification::17||Data Enhancements, Sharing, and Analysis::18||Data Activations and Utilization::20',
    'Salesforce Certified Marketing Cloud Account Engagement Specialist@@60@@90@@72@@Visitors and Prospects::8||Administration::11||Account Engagement Forms, Form Handlers and Landing Pages::20||Lead Management::24||Email Marketing::20||Engagement Studio::17',
    'Salesforce Certified Marketing Cloud Engagement Foundations@@40@@70@@65@@Marketing Concepts::28||Marketing Cloud Engagement Basics::22||Email Sending and Journeys::22||Data Management::18||Reporting and Analytics::10',
    'Salesforce Certified MuleSoft Developer II@@60@@120@@70@@Expose production-ready Anypoint Platform-managed APIs from Mule applications::13||Implement maintainable and modular Mule applications and their Maven builds::25||Implement monitorable Mule applications::15||Implement performant and reliable Mule applications::27||Secure data at rest and in transit::20',
    'Salesforce Certified Omnistudio Consultant@@60@@105@@67@@Omnistudio Fundamentals::16||Flexcards::18||Omniscripts::17||Integration Procedures::17||Data Mappers::17||Best Fit Solutions::15',
    'Salesforce Certified Platform App Builder@@60@@105@@73@@Salesforce Fundamentals::18||Data Modeling and Management::20||Business Logic and Process Automation::32||User Interface::17||App Deployment::13',
    'Salesforce Certified Platform Development Lifecycle and Deployment Architect@@60@@105@@65@@Application Lifecycle Management::8||Planning::13||System Design::15||Building::14||Deploying::14||Testing::13||Releasing::13||Operating::10',
    'Salesforce Certified Platform Sharing and Visibility Architect@@60@@120@@58@@Permissions to Standard Objects, Custom Objects, and Fields::27||Access to Records::39||Access to Other Data::16||Implications of Security Model Choice::18',
    'Salesforce Certified Slack Administrator@@60@@105@@65@@Fundamentals::18||User Lifecycle Management::13||Workspace and Org Management::17||App and AI Administration and Automations::20||Governance, Security and Compliance::22||Enabling Slack Success (Analytics and Adoption)::10',
    'Salesforce Certified Tableau Architect@@54@@105@@63@@Design a Tableau Infrastructure::22||Deploy Tableau Server::37||Monitor and Maintain a Tableau Deployment::41',
    'Salesforce Certified Tableau Next Consultant@@60@@105@@65@@Data Setup::20||Agentic Experiences::25||Embedding, Cross-Cloud, & Interoperability::20||Basic Setup & Admin::10||Visualizations & Dashboards::15||Managing Workspaces & Orgs::10',
    'Salesforce Accredited Agentforce Communications Professional@@55@@90@@56@@Discovery::24||Planning and Design::60||Delivery::16',
    'Salesforce Certified Agentforce Life Sciences Consultant@@60@@105@@62@@Foundations and Administration::36||Engagement Planning::21||Engagement Execution::28||Sampling Inventory Management::15',
    'Salesforce Certified Agentforce Service Consultant@@60@@105@@78@@Industry Knowledge::12||Implementation Strategies::12||Agentforce Service Solution Design::15||Knowledge Management::12||Intake and Interaction Channels::13||Case Management::13||Contact Center Analytics::13||Integrations::10',
    'Salesforce Certified B2C Solution Architect@@60@@120@@63@@Discovery and Customer Success::27||Functional Capabilities and Business Value::7||Architecture Design::18||Data Models and Management::25||Integration::23',
    'Salesforce Certified Experience Cloud Consultant@@60@@105@@62@@Experience Cloud Basics::8||Sharing, Visibility, and Licensing::17||Branding, Personalization, and Content::15||Templates and Themes::10||User Creation and Authentication::13||Adoption and Analytics::5||Administration, Setup, and Configuration::25||Customization Considerations and Limitations::7',
    'Salesforce Certified Marketing Cloud Engagement Administrator@@60@@105@@67@@Digital Marketing Proficiency::13||Subscriber Data Management::18||Setup::38||Channel Management::16||Maintenance::15',
    'Salesforce Certified Marketing Cloud Engagement Specialist@@60@@90@@67@@Email Marketing Best Practices::10||Content Creation and Delivery::24||Marketing Automation::26||Subscriber and Data Management::26||Insights and Analytics::14',
    'Salesforce Certified MuleSoft Integration Foundations@@40@@70@@70@@Identify the roles, responsibilities, and lifecycle of an integration project::17||Recognize and interpret essential integration concepts and terminology::20||Recognize common integration problems, use cases, and technical solutions::17||Explain the common technical complexities and patterns in integration development::18||Describe the components and benefits of Anypoint Platform for system integration::18||Describe the components and benefits of Anypoint Platform for API management::10',
    'Salesforce Certified Omnistudio Developer@@60@@105@@72@@Omnistudio Fundamentals::18||Flexcards::15||Omniscripts::20||Integration Procedures::15||Data Mappers::17||Troubleshooting and Debugging::15',
    'Salesforce Certified Platform Data Architect@@60@@105@@58@@Data Modeling/Database Design::25||Master Data Management::5||Salesforce Data Management::25||Data Governance::10||Large Data Volume Considerations::20||Data Migration::15',
    'Salesforce Certified Platform Foundations@@40@@70@@62@@Salesforce Ecosystem::32||Navigation::28||Data Model::25||Reports & Dashboards::15',
    'Salesforce Certified Platform Strategy Designer@@60@@105@@70@@Value Design::32||Tools and Artifacts::23||Intangible Deliverables::26||Leveraging Adjacent Roles/Skills::19',
    'Salesforce Certified Slack Consultant@@60@@90@@67@@Delivery and Migration::17||Discovery::10||Grid Design::15||Policies and Settings::22||Channel Strategy::10||Governance Structure (Owner and Admin Roles)::8||Learning and Enablement::18',
    'Salesforce Certified Tableau Consultant@@60@@105@@63@@Evaluate Current State::22||Plan and Prepare Data Connections::22||Design and Troubleshoot Calculations and Workbooks::40||Establish Governance and Support Published Content::16',
    'Salesforce Certified Tableau Server Administrator@@50@@90@@64@@Preparation::20||Install & Configure::26||Administration::36||Troubleshooting::12||Migration & Upgrade::6',
    'Salesforce Accredited B2B Commerce Administrator Professional@@60@@90@@75@@Salesforce B2B Commerce Basics::15||Salesforce B2B Commerce App::20||Storefront Deployment::20||Product Organization and Administration::15||Content Integration::7||Storefront Management::17||Advanced Topics::6',
    'Salesforce Certified Agentforce Specialist@@60@@105@@72@@Prompt Engineering::20||Data 360 Fundamentals::20||AI Agents::35||Testing, Deployment, and Maintenance::10||Governance and Observability::10||Multi-Agent Orchestration::5',
    'Salesforce Certified Business Analyst@@60@@105@@72@@Customer Discovery::17||Collaboration with Stakeholders::23||Business Process Mapping::12||Requirements::18||User Stories::18||Development Support and User Acceptance::12',
    'Salesforce Certified Heroku Architect@@60@@105@@72@@Heroku Platform::10||Data::17||Security::15||Heroku Enterprise::28||Architect Applications::15||Integrations::15',
    'Salesforce Certified Marketing Cloud Engagement Consultant@@60@@105@@67@@Discovery and Architecture::16||Integration::20||Account Configuration::12||Automation::20||Data Modeling and Management::21||Messaging::11',
    'Salesforce Certified Marketing Cloud Next Consultant@@60@@105@@72@@Platform Setup & Governance::13||Consent::13||Data Modeling, Identity Resolution & Segmentation::25||Campaign Design, Flow Orchestration & Content::30||Agentforce & AI Innovation::11||Analytics & Performance Insights::8',
    'Salesforce Certified MuleSoft Platform Architect@@60@@120@@70@@Explaining application network basics::7||Establishing organizational and platform foundations::10||Designing and sharing APIs::10||Designing APIs using System, Process, and Experience Layers::12||Governing web APIs on Anypoint Platform::17||Architecting and deploying API implementations::11||Deploying API implementations to CloudHub::11||Meeting API quality goals::10||Monitoring and analyzing application networks::12',
    'Salesforce Certified Platform Administrator@@60@@105@@68@@Configuration and Setup::15||Object Manager and Lightning App Builder::15||Sales and Marketing Applications::10||Service and Support Applications::10||Productivity and Collaboration::10||Data and Analytics Management::17||Automation::15||Agentforce::8',
    'Salesforce Certified Platform Developer@@60@@105@@68@@Developer Fundamentals::27||Process Automation and Logic::28||User Interface::25||Testing, Debugging, and Deployment::20',
    'Salesforce Certified Platform Identity and Access Management Architect@@60@@120@@65@@Identity Management Concepts::17||Accepting Third-Party Identity in Salesforce::21||Salesforce as an Identity Provider::17||Access Management Best Practices::15||Salesforce Identity::12||Community (Partner and Customer)::18',
    'Salesforce Certified Platform User Experience Designer@@60@@105@@65@@Discovery::13||UX Fundamentals::16||Human-Centered Design::12||Declarative Design::27||Testing::11||Salesforce Lightning Design System (SLDS)::21',
    'Salesforce Certified Slack Developer@@60@@90@@67@@Apps in the Slack Platform::7||Design the Interactive Flow of Your App::20||Design Your Workflows: Spotlight on Slack\'s APIs::13||Design a Great User Experience::8||Design for Security::19||Design for Scale::9||Tools::5||APIs for Managing Your Slack::12||Distribute Your App::7',
    'Salesforce Certified Tableau Data Analyst@@60@@105@@65@@Connect To and Transform Data::24||Explore and Analyze Data::41||Create Content::26||Publish and Manage Content on Tableau Server and Tableau Cloud::9',
    'Salesforce Accredited Agentforce Financial Services Professional@@50@@75@@56@@Discovery::12||Define/Design::42||Delivery::46',
    'Salesforce Accredited B2B Commerce Developer Professional@@60@@75@@68@@Checkout Flow Development::10||Reference Implementations::15||Basic Lightning Web Component Development::20||Advanced Lightning Web Component Development::30||Data Management::15||Error Handling and Diagnostics::10',
    'Salesforce Certified Agentforce Sales Consultant@@60@@105@@73@@Sales Lifecycle::20||Consulting and Implementation Strategies::25||Practical Application of Agentforce Sales Expertise::24||Data Management::18||Predictive and Generative AI::13',
    'Salesforce Certified CRM Analytics and Einstein Discovery Consultant@@60@@90@@65@@Admin/Configuration::17||Data Layer::23||Security::16||Analytics Dashboard Design::13||Analytics Dashboard Implementation::19||Einstein Discovery::12',
    'Salesforce Certified JavaScript Developer@@60@@105@@65@@Variables, Types, and Collections::23||Objects, Functions, and Classes::25||Browser and Events::17||Debugging and Error Handling::7||Asynchronous Programming::13||Server Side JavaScript::8||Testing::7',
    'Salesforce Certified Marketing Cloud Engagement Developer@@60@@105@@63@@Data Modeling::14||Programmatic Languages::35||API::22||Data Management::22||Security::7',
    'Salesforce Certified MuleSoft Developer@@60@@120@@70@@Creating Application Networks::7||Designing APIs::8||Accessing and Modifying Mule Events::10||Structuring Mule Applications::10||Building API Implementation Interfaces::7||Using Connectors::10||Processing Records::10||Transforming Data::10||Routing Events::8||Handling Errors::8||Debugging and Troubleshooting Mule Applications::5||Deploying and Managing APIs and Integrations::7',
    'Salesforce Certified MuleSoft Platform Integration Architect@@60@@120@@70@@Initiating integration solutions on the Anypoint Platform::8||Designing for the runtime plane technology architecture::15||Designing architecture using integration paradigms::10||Designing and developing Mule applications::15||Designing automated tests for Mule applications::5||Designing integration solutions to meet persistence requirements::10||Designing integration solutions to meet reliability requirements::8||Designing integration solutions to meet performance requirements::7||Designing integration solutions to meet security requirements::8||Applying DevOps practices and operating integration solutions::14',
    'Salesforce Certified Platform Administrator II@@60@@105@@65@@Security and Access::20||Objects and Applications::19||Auditing and Monitoring::10||Cloud Applications::11||Data and Analytics Management::13||Environment Management and Deployment::7||Process Automation::20',
    'Salesforce Certified Platform Developer II@@60@@120@@70@@Advanced Developer Fundamentals::15||Process Automation, Logic, and Integration::27||User Interface::20||Testing, Debugging, and Deployment::20||Performance::18',
    'Salesforce Certified Platform Integration Architect@@60@@105@@67@@Evaluate the Current System Landscape::8||Evaluate Business Needs::11||Translate Needs to Integration Requirements::22||Design Integration Solutions::28||Build Solution::23||Maintain Integration::8',
    'Salesforce Certified Revenue Management Consultant@@60@@105@@63@@Agentforce Revenue Management Platform Concepts::18||Implementation Readiness::14||Catalog Management::16||Configure, Price, Quote::18||Contracts and Orders::11||Asset Management::16||Invoice Management::7',
    'Salesforce Certified Tableau Desktop Foundations@@40@@70@@48@@Connecting to and Preparing Data::23||Exploring and Analyzing Data::37||Sharing Insights::25||Understanding Tableau Concepts::15'
};

Map<String, Cert__c> byName = new Map<String, Cert__c>();
for (Cert__c c : [SELECT Id, Name, Domains_JSON__c, Overview_Derived_At__c, Num_Questions__c, Duration_Min__c, Passing_Score__c FROM Cert__c]) {
    byName.put(c.Name, c);
}

Integer same = 0; Integer diff = 0; Integer skipped = 0; Integer missing = 0;
List<Cert__c> toUpdate = new List<Cert__c>();
for (String row : rows) {
    List<String> f = row.split('@@');
    Cert__c c = byName.get(f[0]);
    if (c == null) { missing++; System.debug('SKIP not in org: ' + f[0]); continue; }
    List<Map<String, Object>> official = new List<Map<String, Object>>();
    for (String s : f[4].split('\\|\\|')) {
        List<String> p = s.split('::');
        official.add(new Map<String, Object>{ 'name' => p[0], 'weight_pct' => Decimal.valueOf(p[1]) });
    }
    String officialStr = '';
    for (Map<String, Object> m : official) officialStr += m.get('name') + ' ' + m.get('weight_pct') + '%; ';
    Boolean changed = false;
    Boolean seededNow = false;
    if (String.isBlank(c.Domains_JSON__c)) {
        skipped++;
        System.debug((seedMissing ? 'SEED ' : 'SKIP no outline yet (derives on first use): ') + c.Name + ' -> ' + officialStr);
        if (seedMissing) {
            c.Domains_JSON__c = JSON.serialize(official);
            c.Overview_Derived_At__c = DateTime.now();
            changed = true;
            seededNow = true;
        }
    } else {
        String currentStr = '';
        Boolean differs = false;
        try {
            List<Object> cur = (List<Object>) JSON.deserializeUntyped(c.Domains_JSON__c);
            if (cur.size() != official.size()) differs = true;
            for (Integer i = 0; i < cur.size(); i++) {
                Map<String, Object> m = (Map<String, Object>) cur[i];
                currentStr += m.get('name') + ' ' + m.get('weight_pct') + '%; ';
                if (i < official.size()) {
                    Decimal w = Decimal.valueOf(String.valueOf(m.get('weight_pct')));
                    if (String.valueOf(m.get('name')) != String.valueOf(official[i].get('name'))
                        || w != (Decimal) official[i].get('weight_pct')) differs = true;
                }
            }
        } catch (Exception e) {
            differs = true;
            currentStr = '(unreadable) ' + c.Domains_JSON__c;
        }
        if (differs) {
            diff++;
            System.debug('DIFF ' + c.Name + '\n   now:      ' + currentStr + '\n   official: ' + officialStr);
            if (applySections) { c.Domains_JSON__c = JSON.serialize(official); changed = true; }
        } else {
            same++;
            System.debug('SAME ' + c.Name);
        }
    }
    Decimal q = String.isBlank(f[1]) ? null : Decimal.valueOf(f[1]);
    Decimal m2 = String.isBlank(f[2]) ? null : Decimal.valueOf(f[2]);
    Decimal ps = String.isBlank(f[3]) ? null : Decimal.valueOf(f[3]);
    if ((q != null && c.Num_Questions__c != q) || (m2 != null && c.Duration_Min__c != m2) || (ps != null && c.Passing_Score__c != ps)) {
        System.debug('FORMAT ' + c.Name + ' now ' + c.Num_Questions__c + ' q / ' + c.Duration_Min__c + ' min / ' + c.Passing_Score__c
            + '% ; official ' + q + ' q / ' + m2 + ' min / ' + ps + '%');
        if (applyExamFormat || seededNow) {
            if (q != null) c.Num_Questions__c = q;
            if (m2 != null) c.Duration_Min__c = m2;
            if (ps != null) c.Passing_Score__c = ps;
            changed = true;
        }
    }
    if (changed) toUpdate.add(c);
}
System.debug('SUMMARY same=' + same + ' differ=' + diff + ' noOutlineYet=' + skipped + ' notInOrg=' + missing
    + ' updating=' + toUpdate.size() + (applySections || applyExamFormat || seedMissing ? '' : ' (dry run, nothing saved)'));
if (!toUpdate.isEmpty()) update toUpdate;

if ((applySections || seedMissing) && purgeOldReady) {
    Integer deleted = 0;
    for (Cert__c c : toUpdate) {
        Set<String> keep = new Set<String>();
        for (Object o : (List<Object>) JSON.deserializeUntyped(c.Domains_JSON__c)) keep.add(String.valueOf(((Map<String, Object>) o).get('name')));
        List<Question__c> stale = [
            SELECT Id FROM Question__c
            WHERE Cert__c = :c.Id AND Status__c = 'Ready' AND Study_Session__c = null AND Domain__c NOT IN :keep
        ];
        deleted += stale.size();
        if (!stale.isEmpty()) delete stale;
    }
    System.debug('Deleted unclaimed Ready questions under old section names: ' + deleted);
}
