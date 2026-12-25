/// Opt-in sample inputs matching `samples/`. Never auto-loaded as user data.
library;

class SampleInput {
  const SampleInput({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.sourceKind,
    required this.content,
  });

  final String id;
  final String title;
  final String subtitle;
  final String sourceKind;
  final String content;
}

const kSampleInputs = <SampleInput>[
  SampleInput(
    id: 'timetable',
    title: 'College Timetable',
    subtitle: 'Weekly schedule with an intentional Tuesday overlap',
    sourceKind: 'text',
    content: '''B.Tech CSE Semester 5 Timetable
Monday | 09:00 - 10:00 | Data Structures & Algorithms | Room C-204 | Dr. Rao
Monday | 10:00 - 11:00 | Operating Systems | Room C-201 | Prof. Nair
Monday | 11:15 - 12:15 | Database Management Systems | Room C-204 | Dr. Sharma
Monday | 14:00 - 16:00 | DBMS Lab | Lab 3 | Dr. Sharma
Tuesday | 09:00 - 10:00 | Computer Networks | Room C-105 | Prof. Reddy
Tuesday | 10:00 - 11:00 | Operating Systems | Room C-201 | Prof. Nair
Tuesday | 10:30 - 11:30 | Special Seminar: AI Systems | Auditorium | Guest Faculty
Wednesday | 09:00 - 10:00 | Data Structures & Algorithms | Room C-204 | Dr. Rao
Wednesday | 11:15 - 12:15 | Machine Learning Basics | Room C-302 | Dr. Iyer
Thursday | 09:00 - 10:00 | Computer Networks | Room C-105 | Prof. Reddy
Thursday | 14:00 - 15:00 | Database Management Systems | Room C-204 | Dr. Sharma
Friday | 10:00 - 11:00 | Machine Learning Basics | Room C-302 | Dr. Iyer
Friday | 11:15 - 12:15 | Data Structures & Algorithms | Room C-204 | Dr. Rao''',
  ),
  SampleInput(
    id: 'syllabus',
    title: 'Exam Syllabus',
    subtitle: 'Hierarchical checklist that links with timetable free slots',
    sourceKind: 'text',
    content: '''End Semester Examination Syllabus - CSE Sem 5
Subject: Operating Systems
  Chapter 1: Processes & Threads
    - [ ] Process lifecycle and PCB
    - [ ] CPU scheduling algorithms
    - [ ] Multithreading models
  Chapter 2: Synchronization & Deadlocks
    - [ ] Mutexes and semaphores
    - [ ] Banker's algorithm
    - [ ] Deadlock recovery
Subject: Database Management Systems
  Chapter 1: Relational Model & SQL
    - [ ] ER diagrams to relational schema
    - [ ] Normalization (1NF, 2NF, 3NF, BCNF)
  Chapter 2: Transactions & Recovery
    - [ ] ACID properties and serializability
    - [ ] Two-phase locking protocol
    - [ ] Write-ahead logging
Subject: Computer Networks
  Chapter 1: Transport Layer
    - [ ] TCP handshake and flow control
    - [ ] Congestion control (AIMD)''',
  ),
  SampleInput(
    id: 'receipt_1',
    title: 'Restaurant Receipt #1',
    subtitle: 'Udupi Upahar — creates Expenses tracker',
    sourceKind: 'text',
    content: '''Udupi Upahar Restaurant
Date: 2026-12-20
Receipt #: UU-4418
Category: Food
Masala Dosa x2 - ₹140.00
Filter Coffee x2 - ₹80.00
Idli Vada Plate x1 - ₹75.00
GST (5%) - ₹14.75
Total: ₹309.75
Payment: UPI''',
  ),
  SampleInput(
    id: 'receipt_2',
    title: 'Restaurant Receipt #2',
    subtitle: 'Sri Krishna Darshini — appends to existing Expenses',
    sourceKind: 'text',
    content: '''Sri Krishna Darshini
Date: 2026-12-23
Receipt #: SKD-9021
Category: Food
Ghee Roast Dosa x1 - ₹110.00
South Indian Thali x1 - ₹160.00
Buttermilk x2 - ₹60.00
Total: ₹330.00
Payment: Card''',
  ),
  SampleInput(
    id: 'shop_register',
    title: 'Shop Khata Register',
    subtitle: 'Customer debits/credits with verified balances',
    sourceKind: 'text',
    content: '''Lakshmi General Store - Daily Khata Register
2026-12-18 | Ramesh Kumar | Rice 10kg & Oil | Debit: ₹950 | Credit: ₹0
2026-12-19 | Sita Devi | Monthly groceries | Debit: ₹1420 | Credit: ₹500
2026-12-20 | Ramesh Kumar | Cash payment | Debit: ₹0 | Credit: ₹600
2026-12-21 | Arjun Patel | Sugar & Dal 5kg | Debit: ₹680 | Credit: ₹0
2026-12-22 | Meena Rao | Snacks & Tea powder | Debit: ₹310 | Credit: ₹310
2026-12-24 | Sita Devi | Partial settlement | Debit: ₹0 | Credit: ₹420''',
  ),
  SampleInput(
    id: 'seed_log',
    title: 'Terrace Garden Seed Log',
    subtitle: 'Unknown domain — generic schema inference test',
    sourceKind: 'text',
    content: '''Community Terrace Garden Seed Exchange Log
Plot | Crop | Variety | Germination Days | Sun Hours | Status | Keeper
A1 | Tomato | Pusa Ruby | 7 | 6 | Sprouted | Ananya
A2 | Coriander | Pant Haritima | 12 | 4 | Seeded | Karthik
B1 | Okra | Arka Anamika | 8 | 7 | Flowering | Priya
B2 | Mint | Pudina Local | 10 | 3 | Harvestable | Dev
C1 | Chili | Guntur Sannam | 14 | 6 | Seeded | Ananya''',
  ),
  SampleInput(
    id: 'telugu_receipt',
    title: 'Telugu Grocery Receipt (తెలుగు)',
    subtitle: 'Tests Indic script ingestion into Expenses',
    sourceKind: 'text',
    content: '''తేదీ: 2026-12-22
సూపర్ మార్కెట్ రసీదు
బియ్యం 5 కిలోలు - ₹320
పాలు 2 లీటర్లు - ₹120
కూరగాయలు - ₹185
మొత్తం: ₹625
వర్గం: ఆహారం''',
  ),
];
