"""Source text for the bundled, fictional sample corpus and its eval sets.

Everything here is invented (companies, products, people) so the corpus can
ship with the app. gen_corpus.py turns it into PDFs / notes + eval JSON.
"""

HANDBOOK_TITLE = "Orion Labs Employee Handbook 2026"
HANDBOOK = [
    # page 1
    """Welcome to Orion Labs. This handbook explains how we work, what we expect from each other and what the company provides in return. Orion Labs was founded in 2014 in Pune and builds analytics software for regional hospitals and diagnostic chains. Today we are about 340 people spread across three offices: Pune (headquarters), Bengaluru and Lisbon. The handbook is owned by the People Operations team. If anything here is unclear, or if a policy seems to conflict with your employment contract, the contract wins and you should write to people@orionlabs.example so we can fix the text. Policies are reviewed every January and the change log is published on the intranet page called Handbook Updates. Managers are expected to read every revision and walk their team through changes during the next team meeting. New joiners receive a buddy for their first ninety days; the buddy is never your manager and is the right person for questions you feel are too small to ask anyone else. Your first week includes a security briefing, a product demo, a session on our hospital customers and a lunch with the founders. We value written communication, careful decisions and kindness under pressure.""",
    # page 2
    """Working hours and remote work. Orion Labs is a hybrid company. Everyone is expected to be reachable during core hours, which run from 11:00 to 16:00 India Standard Time; outside core hours you may arrange your day as you see fit. Teams meet in the office two days a week. Tuesday and Thursday are our anchor days, chosen so that cross-team meetings, design reviews and onboarding sessions can happen face to face. A fully remote arrangement is possible but must be approved by the Vice President of your function and is reviewed every six months. Employees who work from home receive a monthly remote work stipend of INR 3,000 to cover internet and electricity, paid with salary. In addition, every employee can claim a one-time home office allowance of INR 25,000 for a chair, desk or monitor; the claim must be made within your first six months. Working from another country for more than 14 days in a calendar year requires prior approval from People Operations because of tax and data protection rules. Please keep your calendar up to date so colleagues in Lisbon, who are four and a half hours behind Pune in summer, can find a common slot.""",
    # page 3
    """Leave policy. Full-time employees receive 22 days of paid annual leave per calendar year. Leave accrues at roughly 1.83 days per month, so people who join mid-year receive a pro-rated amount. You may carry over at most 10 unused days into the next year, and carried-over days must be used before March 31 or they lapse. Book leave in the HR portal at least two weeks in advance for absences longer than three days. Sick leave is separate: you have 12 days of paid sick leave each year, and a doctor's note is required only when you are unwell for more than three consecutive working days. Parental leave is generous by design. The birthing parent receives 26 weeks of fully paid leave and the non-birthing parent receives 12 weeks, which can be taken in up to three blocks during the child's first year. Adoptive parents receive the same entitlements. Bereavement leave of 5 days is granted for the loss of an immediate family member, and we do not ask for documentation. Public holidays follow the calendar of your office location and are published every December.""",
    # page 4
    """Expenses and travel. Business expenses must be submitted within 30 days of being incurred using Ledgerly, our expense tool. Receipts are mandatory for any single expense above INR 500. Claims older than 30 days need written approval from your manager and the finance controller. For travel, book through the travel desk so that our negotiated rates and duty-of-care tracking apply. The daily allowance, or per diem, is INR 2,500 for domestic trips and USD 75 for international trips; it covers meals and local transport and is paid without receipts. Flights are booked in economy class, except that premium economy is allowed when the scheduled flight time exceeds eight hours. Hotel stays in metro cities are capped at INR 7,000 per night including taxes; for other cities the cap is INR 4,500. If you extend a business trip for personal travel, the company pays only the fare it would have paid for the original dates. Corporate cards are issued to employees who travel more than four times per year. Alcohol, fines, upgrades and personal entertainment are never reimbursable.""",
    # page 5
    """IT equipment and security. Every engineer receives either a MacBook Pro 14 or a Lenovo ThinkPad T14, and laptops are refreshed every 36 months. All employees must use Bitwarden as their password manager; storing passwords in browsers or documents is not allowed. Access to production systems requires multi-factor authentication with a hardware security key, and the company issues two YubiKeys to each person with production access so that one can be kept as a backup. Customer data from hospitals is classified as Restricted and may never be copied to personal devices or uploaded to external AI tools. Security incidents, including suspected phishing that you clicked, must be reported to security@orionlabs.example within one hour of discovery. Lost or stolen devices must be reported within two hours so that the IT team can trigger a remote wipe. Software installed on company laptops must come from the approved catalogue; requests for new tools go through the IT service desk and are reviewed for licence and privacy risks within five working days. Screens must lock automatically after five minutes of inactivity.""",
    # page 6
    """Performance and growth. Performance reviews happen twice a year, in April and October. Each review combines a self assessment, feedback from at least three peers and a conversation with your manager, followed by a calibration meeting across the department to keep ratings consistent. Promotions are decided only in the October cycle. Every employee has an annual learning budget of INR 40,000 that can be spent on courses, certifications, books or workshops; unused budget does not roll over. You may attend one external conference per year at company cost in addition to the learning budget, and speakers at conferences may attend a second one. Internal mobility is encouraged: after 12 months in your current role you can apply for open positions in other teams without asking your manager first, although we expect you to tell them before the final interview. Mentoring circles meet monthly and are open to everyone. Engineers can also spend one Friday afternoon each month on a self-directed project, which we call Orbit Time.""",
    # page 7
    """Benefits. Orion Labs provides group health insurance that covers the employee, spouse or partner, up to two children and up to two parents or parents-in-law. The sum insured is INR 10 lakh per family per year, and maternity expenses are covered from the first day of employment. Every employee is entitled to a free annual health check at a partner clinic. Employees also participate in the employee stock option plan; grants vest over four years with a one-year cliff, after which options vest monthly. A wellness allowance of INR 1,500 per month can be used for a gym, yoga classes or a sports club. Meals are provided in the office on anchor days. We offer an employee assistance programme with free and confidential counselling sessions for you and your family, available in English, Hindi, Marathi and Portuguese. Life insurance cover equals three times the annual fixed salary. Benefits for employees in Lisbon follow Portuguese law and are described in a separate local annex.""",
    # page 8
    """Conduct, probation and leaving. All new employees serve a probation period of six months. During probation the notice period is 30 days; after confirmation it is 60 days for everyone. Orion Labs has zero tolerance for harassment. Complaints can be raised with any manager or directly with the Internal Committee at icc@orionlabs.example, and retaliation against anyone who raises a concern is itself a disciplinary offence. Conflicts of interest, such as advising a competitor or a customer in a private capacity, must be declared in writing. When you leave, People Operations schedules an exit interview during your last two weeks. All company equipment, including laptops, YubiKeys and access cards, must be returned within 7 days of your last working day; the final settlement is processed after the equipment is received. Alumni are welcome to rejoin, and people who return within two years keep their original joining date for leave purposes. Thank you for reading this far.""",
]

MANUAL_TITLE = "Thermia X200 Heat Pump - Installation and User Manual"
MANUAL = [
    # page 1
    """Safety and product overview. Read this manual completely before installing or operating the Thermia X200 air-to-water heat pump, model number TX-200. Installation and refrigerant work must be performed by a certified installer. The unit contains 1.2 kg of R32 refrigerant, which is mildly flammable; never use an open flame near the outdoor unit and never pierce refrigerant lines. The X200 delivers a rated heating capacity of 8 kW and reaches a coefficient of performance (COP) of 4.6 at an outdoor temperature of 7 degrees Celsius and a water flow temperature of 35 degrees Celsius. It can heat water up to 60 degrees Celsius and operates at outdoor temperatures down to minus 20 degrees Celsius. The sound power level of the outdoor unit is 52 dB(A) in normal operation. The package contains the outdoor unit, the indoor hydraulic module, a wall controller, two anti-vibration feet, a strainer and this manual. Keep children away from the unit and do not insert objects into the fan grille.""",
    # page 2
    """Installation. Choose a location for the outdoor unit with good airflow and away from bedroom windows. Keep a clearance of at least 300 mm behind the unit, 600 mm in front of it and 1000 mm above it so that air can circulate and service is possible. Mount the unit on a level concrete pad at least 100 mm high, or on the supplied wall brackets, to keep it above snow and standing water. The maximum refrigerant pipe length between the outdoor unit and the indoor module is 15 m, and the maximum height difference between them is 7 m. Insulate all pipes with at least 13 mm of closed-cell insulation. In regions where outdoor temperatures fall below minus 5 degrees Celsius, install the optional condensate drain heater, part TX-200-DH, to prevent the drain from freezing. Install the supplied strainer on the return pipe before the indoor module. Flush the heating system before connecting the X200; debris from old radiators is the most common cause of early pump damage.""",
    # page 3
    """Electrical connection and commissioning. The X200 requires a dedicated circuit protected by a 20 A type C circuit breaker and a residual current device. Use a cable with a cross section of at least 3 x 2.5 mm2 between the distribution board and the outdoor unit. Connect the wall controller to the indoor module with the supplied two-wire bus cable. After filling and venting the system, switch on the power and wait until the display shows the home screen. To open the installer commissioning menu, press and hold the MODE and UP buttons together for five seconds, then enter the installer code 0420. In the commissioning menu, select the heating system type: underfloor heating, radiators or a mix of both. The flow temperature can be set between 35 and 55 degrees Celsius; for underfloor heating we recommend 35 degrees Celsius. Finish by running the automatic venting program, which takes about 20 minutes, and record the installation date so that the warranty can be registered.""",
    # page 4
    """Operating modes. The wall controller offers four main modes. Eco mode lowers the target temperature by 2 degrees Celsius and is ideal when the home is empty during the day. Comfort mode keeps the room at the set point you choose. Boost mode runs the compressor at full power for 60 minutes to heat the house or the hot water tank quickly, and then returns to the previous mode automatically. Holiday mode keeps the house at 12 degrees Celsius to protect it from frost while you are away; you can set the return date so that the house is warm when you arrive. The X200 uses weather compensation: it adjusts the flow temperature based on the outdoor temperature using a heating curve from 1 to 9, where the default setting is 4. If rooms are too cold on cold days, raise the curve by one step and wait 24 hours before changing it again. Quiet mode reduces the fan speed by 20 percent between 22:00 and 06:00 to lower noise at night, at a small cost in efficiency.""",
    # page 5
    """Maintenance. Clean the air filter of the indoor module every three months; the replacement filter is part number TX-200-FLT. Switch off the power before opening the cover. Check the system water pressure on the gauge once a month: it should be between 1.0 and 2.0 bar when the system is cold. If the pressure drops below 1.0 bar, top up the system through the filling loop and look for leaks. Keep the outdoor unit free of leaves, snow and ice, and never cover it. Have the X200 serviced once a year by a certified installer; the annual service includes checking the refrigerant circuit, cleaning the evaporator and testing the safety valves. During cold and humid weather the outdoor unit regularly runs a defrost cycle, during which steam may be visible and the fan stops. Defrost cycles of up to 10 minutes are normal and are not a fault. Clean the strainer on the return pipe during every annual service.""",
    # page 6
    """Error codes and warranty. If a fault occurs, the display shows an error code. E14 means low water flow: check that the strainer is clean, that all valves are open and that the system pressure is above 1.0 bar. E21 indicates a fault in the outdoor temperature sensor; the unit continues heating with a fixed flow temperature until the sensor is replaced. E33 means high refrigerant pressure, usually caused by a blocked filter or very low water flow; the unit stops to protect the compressor. E47 is a communication error between the indoor module and the outdoor unit; check the bus cable and restart the system. If an error persists after a restart, contact your installer. The X200 carries a 5 year warranty on all parts. The compressor warranty is extended to 7 years if the product is registered within 30 days of installation. Support is available on the Thermia helpline, 1800 200 4200, every weekday from 09:00 to 18:00.""",
]

ATLAS_NOTES = """# Project Atlas - meeting notes

## 2026-03-04 kickoff
- Goal: replace the ageing patient check-in app used at partner clinics with a single cross-platform app.
- Decision: build the new app with Flutter so one team can ship Android and iOS from one codebase.
- The existing PostgreSQL database stays; no migration to a new database this year.
- Owner: Meera Kulkarni (engineering manager). Design lead: Tomas Reis from the Lisbon office.
- Budget approved: INR 1.8 crore for the first year, including two contract QA engineers.

## 2026-04-15 architecture review
- Offline-first is mandatory because many clinics have unreliable connectivity; check-ins are queued locally and synced when online.
- Sync conflicts are resolved with last-writer-wins per field, except for consent flags, where the most restrictive value always wins.
- Authentication moves to passkeys; SMS one-time passwords stay only as a fallback for older phones.
- Analytics events are sampled at 10 percent to keep data volumes and costs down.

## 2026-06-02 risks and timeline
- Pilot starts with 12 clinics in Pune on 2026-08-01.
- General availability target: 2026-11-15, after the pilot sign-off.
- Top risk: accessibility for elderly patients. Mitigation: minimum touch target of 56 dp and a large-text mode tested with real patients.
- Second risk: Android devices older than five years at reception desks; the team will support Android 8 and newer.
- Weekly status is posted every Friday in the #atlas channel.
"""

SOURDOUGH_LOG = """Sourdough log - weekend baking notes

Starter: rye and wheat starter named Bruno, fed at a 1:5:5 ratio (starter : flour : water) every morning. It peaks about 6 hours after feeding at a kitchen temperature of 24 degrees Celsius.

Standard loaf: 500 g flour made of 400 g strong white bread flour and 100 g whole wheat flour, 375 g water for 75 percent hydration, 100 g ripe starter and 10 g salt.

Method: autolyse flour and water for 45 minutes, then add starter and salt. Four sets of stretch and folds, 30 minutes apart. Bulk fermentation takes about 5 hours at 24 degrees Celsius, until the dough has grown by roughly half. Shape, place in a floured banneton and cold retard in the fridge overnight for 12 to 14 hours.

Baking: preheat the oven with the Dutch oven inside to 250 degrees Celsius for 45 minutes. Bake with the lid on for 20 minutes, then remove the lid, lower to 230 degrees Celsius and bake another 25 minutes until the crust is deep brown. Let the loaf cool for at least one hour before slicing.

Troubleshooting: a dense, gummy crumb usually meant under-fermentation; adding an extra hour of bulk fixed it. Flat loaves came from over-proofing in summer, when the kitchen reached 29 degrees Celsius; in summer I cut bulk fermentation to about 3.5 hours.

Best result so far: the 2026-09-14 bake with 10 percent spelt flour replacing part of the white flour.
"""

H = "orion-handbook.pdf"
M = "thermia-x200-manual.pdf"
A = "project-atlas-notes.md"
S = "sourdough-log.txt"

# (question, doc, page). Mix of paraphrased questions (favour dense retrieval)
# and exact identifiers / numbers (favour keyword retrieval).
EVAL = [
    ("Which city is Orion Labs headquartered in?", H, 1),
    ("Who should I email if a handbook policy is unclear?", H, 1),
    ("How long does a new joiner keep their onboarding buddy?", H, 1),
    ("What are the core hours everyone must be available?", H, 2),
    ("Which days of the week do teams come into the office?", H, 2),
    ("How much is the monthly stipend for working from home?", H, 2),
    ("Can I work from another country for a few weeks?", H, 2),
    ("How many vacation days do I get per year?", H, 3),
    ("What happens to unused leave days at the end of the year?", H, 3),
    ("When do I need a doctor's note for sick leave?", H, 3),
    ("How much parental leave does the non-birthing parent get?", H, 3),
    ("What is the deadline for submitting expenses in Ledgerly?", H, 4),
    ("What is the per diem for international trips?", H, 4),
    ("When am I allowed to fly premium economy?", H, 4),
    ("What should I do if my laptop is stolen?", H, 5),
    ("Which password manager is mandatory?", H, 5),
    ("How often are performance reviews held?", H, 6),
    ("What is Orbit Time?", H, 6),
    ("How does stock option vesting work?", H, 7),
    ("What is the notice period after probation is confirmed?", H, 8),
    ("How much refrigerant does the TX-200 contain?", M, 1),
    ("What is the COP of the X200 heat pump?", M, 1),
    ("How loud is the outdoor unit?", M, 1),
    ("How much space should I leave above the outdoor unit?", M, 2),
    ("What is the maximum pipe length between the indoor and outdoor units?", M, 2),
    ("When is part TX-200-DH needed?", M, 2),
    ("What circuit breaker does the heat pump need?", M, 3),
    ("What is the installer code for the commissioning menu?", M, 3),
    ("What flow temperature is recommended for underfloor heating?", M, 3),
    ("How long does Boost mode run?", M, 4),
    ("What temperature does holiday mode keep the house at?", M, 4),
    ("How do I make the heating warmer on cold days?", M, 4),
    ("How often should the air filter be cleaned?", M, 5),
    ("What water pressure is normal for the system?", M, 5),
    ("Is it a problem that the outdoor unit stops and steams for a few minutes?", M, 5),
    ("What does error E14 mean?", M, 6),
    ("Which framework was chosen for the new check-in app?", A, 1),
    ("Is Project Atlas migrating away from PostgreSQL?", A, 1),
    ("How are sync conflicts on consent flags resolved?", A, 1),
    ("When does the Atlas pilot start and with how many clinics?", A, 1),
    ("What is the minimum touch target size for accessibility?", A, 1),
    ("Which is the oldest Android version Atlas will support?", A, 1),
    ("What budget was approved for Project Atlas?", A, 1),
    ("What feeding ratio does the starter Bruno use?", S, 1),
    ("What hydration does the standard loaf use?", S, 1),
    ("How long is bulk fermentation at 24 degrees?", S, 1),
    ("At what temperature does the bread bake with the lid on?", S, 1),
    ("Why was my crumb dense and gummy?", S, 1),
    ("How long should the dough stay in the fridge overnight?", S, 1),
    ("Which bake gave the best result?", S, 1),
]

# Questions the corpus cannot answer; used to check the router abstains.
UNANSWERABLE = [
    "What is the salary of the Orion Labs CEO?",
    "How do I connect the X200 heat pump to Wi-Fi?",
    "What is Orion Labs' current share price?",
    "Can the X200 be powered directly by solar panels?",
    "Which programming language is the Atlas backend written in?",
    "What is the capital of Australia?",
    "How many employees work in the Lisbon office?",
    "What brand of Dutch oven is used for the sourdough?",
    "Does Orion Labs offer a company car?",
    "What is the refrigerant used in the X300 model?",
]
