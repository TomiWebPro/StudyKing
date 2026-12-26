// Where things are in the picture of the room of 2077.
//
// The camera is the one of the 1999 room, so that one can become the other.
import 'dart:math' as math;

/// The eye: how far to the side, how high, and how far before the wall. The
/// picture lies one metre before the wall, so high and around this height.
const double eyeX = -0.28, eyeY = 3, eyeZ = 7.5;
const double planeZ = 1, planeHigh = 3.9, planeMiddle = 1.25;
const double planeWide = planeHigh * 16 / 9;

/// The plate of the room goes on to the right of the picture, for a view of it
/// that lies at the side of a wide window. So many pictures wide it is.
const double roomWide = 4 / 3;

/// The horizon of the city, as a height on the wall. The room is looked down
/// on, the window is not.
const double horizon = 1.72;

/// The opening in the wall: its sides, and how much its corners are cut.
const double openLeft = -1.5,
    openRight = 4.4,
    openLow = 0.5,
    openHigh = 3.02,
    openCut = 0.42;

/// What the atlas shows of each depth of the city, on the wall, in metres. It
/// is a little more than the opening, for an eye that moves.
const double cityLeft = -2.1, cityRight = 4.4, cityLow = 0.2, cityHigh = 3.45;
const int cityWide = 1560, cityTall = 780;

/// The part of the wall where the tower with the time is seen, which has a
/// picture of its own, and the depth of the city it stands in.
const double towerLeft = 1.44, towerRight = 2.44, towerLow = 2.0, towerHigh = 3.45;
const int towerWide = 640, towerTall = 928, towerRow = 1;

/// Metres on the wall for a pixel of a plate that is 1920 wide.
const double pixel = planeWide * eyeZ / (eyeZ - planeZ) / 1920;

double smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// Light to a byte, finer in the dark.
int byteOf(double light, double most) =>
    (math.sqrt((light / most).clamp(0.0, 1.0)) * 255).round();
