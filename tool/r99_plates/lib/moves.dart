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
    this.peel = 0,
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

  /// How far parts that go into another one are turned meanwhile, in radians.
  final double peel;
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
      540,
      [
        (0, 5), (3, 15), (2, 10), (2, 11), (2, 12), (1, 4), (0, 13), (1, 14),
        (3, 16), (3, 17), (25, 36), (24, 36), //
      ],
      glide: (350, 930),
      peel: 0.08,
    ),
    Move(
      105,
      655,
      [
        (4, 6), (7, 23), (6, 18), (6, 19), (6, 20), (4, 21), (5, 22), (7, 24),
        (7, 25), //
      ],
      on: 0,
      glide: (465, 1080),
    ),
    Move(
      205,
      770,
      [
        (8, 7), (11, 31), (10, 26), (10, 27), (10, 28), (8, 29), (9, 30),
        (11, 32), (11, 33), //
      ],
      on: 1,
      glide: (575, 1250),
    ),
    Move(295, 880, [(12, 8), (14, 34), (13, 8), (15, 34)], on: 2),
    Move(
      375,
      1000,
      [(16, 3), (18, 37), (17, 3), (19, 37), (20, 9), (21, 9)],
      on: 3,
      lift: 0.05,
    ),
    Move(440, 1100, [(22, 35), (23, 35)], on: 4, lift: 0.08),
    Move(60, 700, [(26, 0)]),
    Move(115, 800, [(27, 1), (28, 2)], out: -0.55),
  ],
  light: (180, 1060),
);

/// Books narrow into bands of paint, one on top of the other; the tall one
/// is two of them. Of the roof, one half lies down under the lantern and the
/// other one curls up as the cone. The chimney, always a stub of pencil, goes
/// to its top first and is the point again.
const Moves _homePractice = Moves(
  [
    Move(0, 560, [
      (3, 5), (2, 5), (0, 13), (1, 11), (0, 14), (1, 16), //
    ], peel: 0.24),
    Move(105, 670, [(7, 0), (6, 0), (4, 0), (5, 0)], on: 0, peel: 0.24),
    Move(
      205,
      780,
      [(11, 2), (11, 1), (10, 2), (8, 1), (9, 2)],
      on: 1,
      peel: 0.24,
    ),
    Move(295, 890, [(12, 3)], on: 2),
    Move(375, 1000, [(17, 4)], on: 3),
    Move(445, 1120, [(21, 7), (19, 6)], on: 4),
    Move(505, 1250, [(16, 9), (20, 9), (18, 8)], on: 5),
    Move(330, 900, [(22, 10), (23, 10)], on: 6),
    Move(70, 780, [(26, 12), (27, 15), (28, 12), (24, 15), (25, 12)]),
    // The rest of the uppermost book, whose lid is in plain sight and so
    // becomes the band itself. Its pages keep below that lid.
    Move(295, 890, [(14, 3), (13, 3)], on: 2, peel: 0.24),
    Move(295, 890, [(15, 3)], on: 2, lift: -0.08),
  ],
  light: (190, 1090),
  arc: 0.08,
);

/// The lean book falls open, the stack behind it gets thin and becomes the
/// lamp, and the roof is its shade.
const Moves _homeMentor = Moves(
  [
    Move(0, 600, [(26, 8), (27, 10), (28, 9), (27, 11)], out: 0.1),
    Move(115, 700, [(3, 0), (2, 1), (0, 0), (1, 0), (24, 12), (25, 12)]),
    Move(225, 820, [(7, 2), (6, 4), (4, 2), (5, 2)], on: 1),
    Move(325, 950, [(11, 3), (10, 3), (8, 3), (9, 3)], on: 2),
    Move(415, 1090, [(15, 5), (14, 5), (12, 5), (13, 5)], on: 3),
    Move(495, 1250, [
      (16, 7), (18, 7), (17, 7), (19, 7), (21, 7), (20, 6), (22, 6), (23, 6), //
    ], on: 4),
  ],
  light: (220, 1180),
);

/// Books are ground to sand between the foot and the roof; the lit window is
/// the window of the small house.
const Moves _homeFocus = Moves(
  [
    Move(0, 560, [
      (3, 0), (0, 1), (2, 0), (1, 0), (24, 16), (25, 15), //
    ], peel: 0.24),
    Move(115, 690, [(7, 11), (6, 11), (4, 11), (5, 11)], on: 0, peel: 0.24),
    Move(225, 820, [(11, 10), (10, 13), (8, 10), (9, 12)], on: 1, peel: 0.24),
    Move(325, 950, [(15, 10), (14, 14), (12, 10), (13, 10)], on: 2, peel: 0.24),
    // The roof rides on the books, or they would grow through it. The posts
    // never get past the lid that they carry.
    Move(
      385,
      1160,
      [
        (16, 2), (18, 3), (17, 2), (19, 3), //
        (20, 3), (21, 3), (22, 3), (23, 3),
      ],
      on: 3,
      lift: 0.03,
    ),
    // The board in front goes to the post in front, or the pages would have to
    // go through it.
    Move(385, 1160, [(26, 4), (26, 5)], out: 0.3),
    Move(385, 1160, [(28, 8), (28, 9)]),
    Move(385, 1160, [(27, 6), (27, 7)], out: -0.4),
  ],
  light: (170, 1000),
  glass: (500, 1250),
);

/// The drawers close, and each is a band of paint.
const Moves _subjectsPractice = Moves(
  [
    Move(
      240,
      800,
      [
        (10, 5), (15, 5), (16, 0), (17, 0), (13, 5), (14, 5), (11, 5), (12, 5),
        (4, 5), (5, 0), (36, 15), //
      ],
      glide: (0, 420),
    ),
    Move(
      335,
      900,
      [
        (18, 1), (23, 1), (24, 1), (25, 1), (21, 1), (22, 1), (19, 1), (20, 1),
        (6, 1), //
      ],
      on: 0,
      glide: (85, 530),
    ),
    Move(
      425,
      1005,
      [
        (26, 2), (31, 2), (32, 2), (33, 2), (29, 2), (30, 2), (27, 2), (28, 2),
        (7, 2), //
      ],
      on: 1,
      glide: (170, 640),
    ),
    Move(505, 1100, [(34, 3), (8, 4)], on: 2),
    Move(
      570,
      1190,
      [(3, 9), (37, 9), (9, 8), (3, 6), (37, 7)],
      on: 3,
      lift: 0.04,
    ),
    Move(620, 1250, [(35, 10)], on: 4),
    Move(180, 860, [(0, 11), (0, 16)], out: 0.1),
    Move(240, 960, [(1, 13), (1, 14), (2, 12)], out: 0.1),
  ],
  light: (380, 1140),
);

/// The lowest drawer opens into the book, with a cheek for its cover. The
/// other cheek and the back are the arms already, the drawers between them
/// draw together into foot and joint, and the top one, with its light, is the
/// shade.
const Moves _subjectsMentor = Moves(
  [
    Move(
      240,
      800,
      [
        (15, 9), (16, 11), (14, 10), (10, 9), (17, 11), (13, 9), (11, 9),
        (12, 11), (4, 10), (5, 11), (36, 12), //
      ],
      glide: (0, 420),
    ),
    Move(
      335,
      900,
      [
        (18, 0), (19, 1), (23, 0), (24, 0), (25, 0), (21, 0), (22, 0), (20, 1),
        (6, 0), //
      ],
      glide: (85, 530),
    ),
    Move(375, 1000, [(1, 2)], on: 1),
    Move(
      425,
      1020,
      [
        (26, 4), (31, 4), (32, 4), (33, 4), (29, 4), (30, 4), (27, 4), (28, 4),
        (7, 4), //
      ],
      // They go down with the drawers below them, and up along the arm.
      on: 1,
      glide: (170, 640),
    ),
    Move(470, 1120, [(2, 3)], on: 3),
    Move(540, 1250, [(34, 7), (3, 6), (37, 6), (9, 5), (8, 7), (35, 7)], on: 4),
    Move(180, 820, [(0, 8)]),
  ],
  light: (380, 1180),
);

/// The case is the frame: lid, floor and three posts. Its cards run through.
const Moves _subjectsFocus = Moves(
  [
    Move(
      240,
      790,
      [
        (10, 0), (15, 0), (16, 0), (17, 0), (13, 1), (14, 1), (11, 0), (12, 0),
        (4, 0), (5, 1), (36, 15), (36, 16), //
      ],
      glide: (0, 420),
    ),
    Move(
      335,
      890,
      [
        (23, 11), (24, 11), (18, 11), (25, 11), (21, 12), (22, 11), (19, 5),
        (20, 7), (6, 11), //
      ],
      on: 0,
      glide: (85, 530),
    ),
    Move(
      425,
      1010,
      [
        (31, 10), (32, 10), (26, 10), (33, 10), (29, 10), (30, 10), (27, 9),
        (28, 9), (7, 10), //
      ],
      on: 1,
      glide: (170, 640),
    ),
    Move(480, 1120, [(34, 13), (35, 14)]),
    Move(450, 1190, [(3, 2), (37, 2), (9, 3), (8, 2)], lift: 0.02),
    Move(200, 1000, [(0, 8), (1, 4), (2, 6)]),
  ],
  light: (390, 1110),
  glass: (560, 1250),
);

/// The tower thins into the two arms; its lantern climbs under the shade.
const Moves _practiceMentor = Moves(
  [
    Move(0, 540, [(5, 0), (5, 1)]),
    Move(115, 680, [(0, 2), (1, 2)], on: 0),
    Move(230, 830, [(2, 4)], on: 1),
    Move(340, 1000, [(3, 3), (4, 3)], on: 2),
    Move(
      450,
      1250,
      [(9, 7), (7, 7), (6, 5), (8, 6), (10, 6)],
      on: 3,
      lift: 0.03,
    ),
    Move(110, 840, [(11, 8), (12, 9), (16, 12)]),
    Move(230, 980, [(13, 10), (15, 11), (14, 11)]),
  ],
  light: (230, 1180),
);

/// Paint runs into the glass as sand, and the shavings stand up as posts.
const Moves _practiceFocus = Moves(
  [
    Move(0, 560, [(5, 0), (5, 1)]),
    Move(110, 690, [(0, 11), (1, 11)], on: 0),
    Move(215, 820, [(2, 12)], on: 1),
    Move(315, 960, [(3, 10), (4, 10)], on: 2),
    Move(480, 1250, [(9, 2), (8, 3), (6, 3), (7, 2), (10, 2)], on: 3),
    Move(90, 790, [(11, 8), (16, 9)]),
    Move(190, 920, [(13, 4), (13, 5)]),
    Move(290, 1050, [(14, 6), (14, 7)]),
    Move(350, 1000, [(12, 13), (15, 14), (12, 16), (15, 15)]),
  ],
  light: (210, 1060),
  arc: 0.42,
  glass: (360, 1240),
);

/// The pages run down as sand, the arms are the posts, and the light falls
/// through the neck like a grain.
const Moves _mentorFocus = Moves(
  [
    Move(0, 560, [(0, 0), (1, 1), (8, 0), (10, 1)]),
    Move(110, 760, [
      (9, 11), (11, 11), (12, 16), (12, 15), (11, 13), (9, 14), //
    ]),
    Move(220, 980, [
      (3, 8), (2, 4), (2, 6), (4, 5), (4, 7), (4, 9), (3, 12), //
    ]),
    // The upper arm holds the shade until it is a post under the lid.
    Move(330, 1200, [(6, 3), (5, 2)], on: 2),
    Move(380, 1120, [(7, 10)], on: 3),
  ],
  light: (190, 1130),
  arc: 0.1,
  glass: (420, 1250),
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
