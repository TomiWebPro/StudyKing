// Who becomes what, and when: the way from one object to the next, thing by
// thing. Numbers of parts are places in the lists of `scenes.dart`; times are
// milliseconds and are stretched so that the last thing arrives in time.

/// One thing on its way: a book with its boards and pages, a drawer, an arm.
class Move {
  const Move(
    this.from,
    this.to,
    this.parts, {
    this.on,
    this.glide,
    this.lift = 0,
    this.out = 0,
  });

  final double from, to;

  /// The parts of the first object and what each of them becomes. The first
  /// pair with a part has all of it; the others come out of it, or go into it.
  final List<(int, int)> parts;

  /// The move whose thing this one stands on. It is carried when that grows.
  final int? on;

  /// When a drawer slides, in or out.
  final (double, double)? glide;

  /// How far it leaves the straight way, up and towards us.
  final double lift, out;
}

/// All moves between two objects, the way of the light from one to the other
/// and, for the hourglass, when its glass is filled in.
class Moves {
  const Moves(this.list, {required this.light, this.arc = 0.3, this.glass});

  final List<Move> list;
  final (double, double) light;

  /// How far the light swings out towards us.
  final double arc;
  final (double, double)? glass;
}

/// The lean book splits into the cheeks, books become drawers from the ground
/// up, and the roof lies down as the lid.
const Moves _homeSubjects = Moves(
  [
    Move(
      0,
      380,
      [
        (0, 5), (3, 15), (2, 10), (2, 11), (2, 12), (1, 4), (0, 13), (1, 14),
        (3, 16), (3, 17), (25, 36), (24, 36), //
      ],
      glide: (470, 900),
    ),
    Move(
      90,
      470,
      [
        (4, 6), (7, 23), (6, 18), (6, 19), (6, 20), (4, 21), (5, 22), (7, 24),
        (7, 25), //
      ],
      on: 0,
      glide: (580, 1010),
    ),
    Move(
      180,
      560,
      [
        (8, 7), (11, 31), (10, 26), (10, 27), (10, 28), (8, 29), (9, 30),
        (11, 32), (11, 33), //
      ],
      on: 1,
      glide: (690, 1120),
    ),
    Move(270, 650, [(12, 8), (14, 34), (13, 8), (15, 34)], on: 2),
    Move(
      330,
      820,
      [(16, 3), (18, 37), (17, 3), (19, 37), (20, 9), (21, 9)],
      on: 3,
      lift: 0.05,
    ),
    Move(420, 860, [(22, 35), (23, 35)], on: 4, lift: 0.08),
    Move(0, 600, [(26, 0)]),
    Move(0, 640, [(27, 1), (28, 2)], out: -0.55),
  ],
  light: (230, 860),
);

/// Books narrow into bands of paint, one on top of the other; the tall one
/// is two of them. Of the roof, one half lies down under the lantern and the
/// other one curls up as the cone. The chimney, always a stub of pencil, goes
/// to its top first and is the point again.
const Moves _homePractice = Moves(
  [
    Move(0, 400, [
      (3, 5), (2, 5), (0, 13), (1, 11), (0, 14), (1, 16), //
    ]),
    Move(80, 480, [(7, 0), (6, 0), (4, 0), (5, 0)], on: 0),
    Move(160, 590, [(11, 2), (11, 1), (10, 2), (8, 1), (9, 2)], on: 1),
    Move(240, 660, [(15, 3), (14, 3), (12, 3), (13, 3)], on: 2),
    Move(280, 710, [(17, 4)], on: 3),
    Move(300, 760, [(21, 7), (19, 6)], on: 4),
    Move(320, 820, [(16, 9), (20, 9), (18, 8)], on: 5),
    Move(220, 600, [(22, 10), (23, 10)], on: 6),
    Move(0, 520, [(26, 12), (27, 15), (28, 12), (24, 15), (25, 12)]),
  ],
  light: (180, 800),
  arc: 0.08,
);

/// The lean book falls open, the stack behind it gets thin and becomes the
/// lamp, and the roof is its shade.
const Moves _homeMentor = Moves(
  [
    Move(0, 460, [(26, 8), (27, 10), (28, 9), (27, 11)], out: 0.1),
    Move(60, 480, [(3, 0), (2, 1), (0, 0), (1, 0), (24, 12), (25, 12)]),
    Move(150, 580, [(7, 2), (6, 4), (4, 2), (5, 2)], on: 1),
    Move(240, 690, [(11, 3), (10, 3), (8, 3), (9, 3)], on: 2),
    Move(330, 780, [(15, 5), (14, 5), (12, 5), (13, 5)], on: 3),
    Move(400, 900, [
      (16, 7), (18, 7), (17, 7), (19, 7), (21, 7), (20, 6), (22, 6), (23, 6), //
    ], on: 4),
  ],
  light: (260, 900),
);

/// Books are ground to sand between the foot and the roof; the lit window is
/// the window of the small house.
const Moves _homeFocus = Moves(
  [
    Move(0, 420, [(3, 0), (2, 1), (0, 0), (1, 1), (24, 16), (25, 15)]),
    Move(90, 540, [(7, 11), (6, 11), (4, 11), (5, 11)], on: 0),
    Move(170, 640, [(11, 10), (10, 13), (8, 10), (9, 12)], on: 1),
    Move(250, 700, [(15, 10), (14, 14), (12, 10), (13, 10)], on: 2),
    // The posts never get past the lid that they carry.
    Move(240, 880, [
      (16, 2), (18, 3), (17, 2), (19, 3), (20, 3), (21, 3), (22, 3), (23, 3), //
    ], lift: 0.03),
    Move(220, 880, [(26, 8), (26, 9)]),
    Move(220, 880, [(28, 4), (28, 5)], out: 0.3),
    Move(220, 880, [(27, 6), (27, 7)], out: -0.4),
  ],
  light: (150, 760),
  glass: (430, 1000),
);

/// The drawers close, and each is a band of paint.
const Moves _subjectsPractice = Moves(
  [
    Move(
      200,
      600,
      [
        (10, 5), (15, 5), (16, 0), (17, 0), (13, 5), (14, 5), (11, 5), (12, 5),
        (4, 5), (5, 0), (36, 15), //
      ],
      glide: (0, 260),
    ),
    Move(
      290,
      690,
      [
        (18, 1), (23, 1), (24, 1), (25, 1), (21, 1), (22, 1), (19, 1), (20, 1),
        (6, 1), //
      ],
      on: 0,
      glide: (50, 330),
    ),
    Move(
      380,
      780,
      [
        (26, 2), (31, 2), (32, 2), (33, 2), (29, 2), (30, 2), (27, 2), (28, 2),
        (7, 2), //
      ],
      on: 1,
      glide: (100, 400),
    ),
    Move(470, 870, [(34, 3), (8, 4)], on: 2),
    Move(
      540,
      980,
      [(3, 9), (37, 9), (9, 8), (3, 6), (37, 7)],
      on: 3,
      lift: 0.04,
    ),
    Move(560, 990, [(35, 10)], on: 4),
    Move(180, 720, [(0, 11), (0, 16)], out: 0.1),
    Move(180, 720, [(1, 13), (1, 14), (2, 12)], out: 0.1),
  ],
  light: (400, 940),
);

/// The lowest drawer opens into the book, with a cheek for its cover. The
/// other cheek and the back are the arms already, the drawers between them
/// draw together into foot and joint, and the top one, with its light, is the
/// shade.
const Moves _subjectsMentor = Moves(
  [
    Move(
      200,
      640,
      [
        (15, 9), (16, 11), (14, 10), (10, 9), (17, 11), (13, 9), (11, 9),
        (12, 11), (4, 10), (5, 11), (36, 12), //
      ],
      glide: (0, 260),
    ),
    Move(
      260,
      700,
      [
        (18, 0), (19, 1), (23, 0), (24, 0), (25, 0), (21, 0), (22, 0), (20, 1),
        (6, 0), //
      ],
      glide: (50, 330),
    ),
    Move(270, 760, [(1, 2)], on: 1),
    Move(
      320,
      760,
      [
        (26, 4), (31, 4), (32, 4), (33, 4), (29, 4), (30, 4), (27, 4), (28, 4),
        (7, 4), //
      ],
      // They go down with the drawers below them, and up along the arm.
      on: 1,
      glide: (100, 400),
    ),
    Move(330, 820, [(2, 3)], on: 3),
    Move(380, 920, [(34, 7), (3, 6), (37, 6), (9, 5), (8, 7), (35, 7)], on: 4),
    Move(180, 620, [(0, 8)]),
  ],
  light: (380, 920),
);

/// The case is the frame: lid, floor and three posts. Its cards run through.
const Moves _subjectsFocus = Moves(
  [
    Move(
      180,
      580,
      [
        (10, 0), (15, 0), (16, 0), (17, 0), (13, 1), (14, 1), (11, 0), (12, 0),
        (4, 0), (5, 1), (36, 15), (36, 16), //
      ],
      glide: (0, 260),
    ),
    Move(
      260,
      680,
      [
        (23, 11), (24, 11), (18, 11), (25, 11), (21, 12), (22, 11), (19, 5),
        (20, 7), (6, 11), //
      ],
      on: 0,
      glide: (50, 330),
    ),
    Move(
      340,
      770,
      [
        (31, 10), (32, 10), (26, 10), (33, 10), (29, 10), (30, 10), (27, 9),
        (28, 9), (7, 10), //
      ],
      on: 1,
      glide: (100, 400),
    ),
    Move(400, 880, [(34, 13), (35, 14)]),
    Move(380, 900, [(3, 2), (37, 2), (9, 3), (8, 2)], lift: 0.02),
    Move(200, 800, [(0, 8), (1, 4), (2, 6)]),
  ],
  light: (400, 880),
  glass: (560, 1080),
);

/// The tower thins into the two arms; its lantern climbs under the shade.
const Moves _practiceMentor = Moves(
  [
    Move(0, 440, [(5, 0), (5, 1)]),
    Move(80, 540, [(0, 2), (1, 2)], on: 0),
    Move(160, 620, [(2, 4)], on: 1),
    Move(240, 720, [(3, 3), (4, 3)], on: 2),
    Move(
      320,
      840,
      [(9, 7), (7, 7), (6, 5), (8, 6), (10, 6)],
      on: 3,
      lift: 0.03,
    ),
    Move(0, 560, [(11, 8), (12, 9), (16, 12)]),
    Move(0, 560, [(13, 10), (15, 11), (14, 11)]),
  ],
  light: (260, 840),
);

/// Paint runs into the glass as sand, and the shavings stand up as posts.
const Moves _practiceFocus = Moves(
  [
    Move(0, 440, [(5, 0), (5, 1)]),
    Move(80, 560, [(0, 11), (1, 11)], on: 0),
    Move(160, 640, [(2, 12)], on: 1),
    Move(240, 720, [(3, 10), (4, 10)], on: 2),
    Move(400, 900, [(9, 2), (8, 3), (6, 3), (7, 2), (10, 2)], on: 3),
    Move(0, 640, [(11, 8), (16, 9)]),
    Move(40, 680, [(13, 4), (13, 5)]),
    Move(80, 720, [(14, 6), (14, 7)]),
    Move(120, 640, [(12, 13), (15, 14), (12, 16), (15, 15)]),
  ],
  light: (200, 780),
  arc: 0.42,
  glass: (240, 860),
);

/// The pages run down as sand, the arms are the posts, and the light falls
/// through the neck like a grain.
const Moves _mentorFocus = Moves(
  [
    Move(0, 460, [(0, 0), (1, 1), (8, 0), (10, 1)]),
    Move(60, 600, [
      (9, 11), (11, 11), (12, 16), (12, 15), (11, 13), (9, 14), //
    ]),
    Move(140, 760, [
      (3, 8), (2, 4), (2, 6), (4, 5), (4, 7), (4, 9), (3, 12), //
    ]),
    // The upper arm holds the shade until it is a post under the lid.
    Move(200, 860, [(6, 3), (5, 2)], on: 2),
    Move(200, 800, [(7, 10)], on: 3),
  ],
  light: (170, 860),
  arc: 0.1,
  glass: (300, 940),
);

const Map<(String, String), Moves> allMoves = {
  ('home', 'subjects'): _homeSubjects,
  ('home', 'practice'): _homePractice,
  ('home', 'mentor'): _homeMentor,
  ('home', 'focus'): _homeFocus,
  ('subjects', 'practice'): _subjectsPractice,
  ('subjects', 'mentor'): _subjectsMentor,
  ('subjects', 'focus'): _subjectsFocus,
  ('practice', 'mentor'): _practiceMentor,
  ('practice', 'focus'): _practiceFocus,
  ('mentor', 'focus'): _mentorFocus,
};
