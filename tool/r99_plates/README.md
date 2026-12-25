# Plates of the 1999 interface

The still lifes in `assets/r99/` are not photographs or downloaded art. This
small path tracer, written for StudyKing, computes them from the shapes in
`lib/scenes.dart`: one room, one window, one camera, and a different object on
the plinth for each main tab.

| Scene | Tab | Object |
|---|---|---|
| `home` | Home | books stacked into a house, one window lit |
| `subjects` | Subjects | a card catalogue whose drawers are stairs |
| `practice` | Practice | a pencil that is a lighthouse |
| `mentor` | Mentor | a desk lamp bent over an open book |
| `focus` | Focus | an hourglass with a house on the fallen sand |

It is a separate package, so the app does not depend on it and the root
analyzer skips it.

```
cd tool/r99_plates
dart pub get
dart compile exe bin/render.dart -o render.exe
./render.exe home night 1920 64 ../../assets/r99/home_night.jpg 84
./render.exe home day 1920 36 ../../assets/r99/home_day.jpg 80
```

The arguments are scene, light, width, samples per pixel, output file and JPEG
quality. A final plate takes one to four minutes on 16 cores; 480 pixels and 9
samples are enough to judge a change.

## From one object to the next

`bin/morph.dart` traces what happens between two plates, as a film of 73
frames that lie evenly in time; the app gives them their pace. `lib/moves.dart`
says who becomes what and when, thing by thing, for each of the ten pairs: a
book with its boards and pages becomes a drawer with its front and its handle.
`lib/morph.dart` turns that into a scene for any moment: size, angle, shape and
material of each part. `lib/film.dart` develops the light, the same way for
plates and frames.

```
dart compile exe bin/morph.dart -o morph.exe
./morph.exe home subjects night 12 ../../assets/r99/morph/home_subjects_night.r99
./morph.exe home subjects night 6 look.jpg 10,20,30,40
```

How a thing moves is in `_heavy` in `lib/morph.dart`: it leaves and arrives
without a jerk, is fastest a little before the middle and never swings past its
place. The next move in `lib/moves.dart` begins while the last one is still
under way, from the base upwards, so a film has one swell of speed and nothing
stands and waits. `on` puts things on those that carry them. `peel` is for
covers that sink into their book: lying flat they would be gone from one frame
to the next, so they open a little, like a door, and go in end first. Each frame
sees 48 moments of its time through a shutter that opens and closes softly,
which leaves a trace without steps behind whatever is fast.

The arguments are the two scenes, the light, samples per pixel and the output
file. A name that ends in `.jpg` gives a quick look at some frames side by
side; the sixth argument picks them. Only pairs in the order of the table above
are needed, because the app runs the film backwards for the way back. A film
takes five to ten minutes on 16 cores.

A `.r99` file holds the letters `R99F`, the number of frames (16 bits), the
length of each one (32 bits) and then the JPEG files one after the other, all
little-endian. Frames are finest at both ends, 640 pixels wide, and get
down to 544 on the way in steps too small to see; the quality is lowered until
the film weighs no more than 880 KB. `lib/jpeg.dart` writes them, with Huffman
tables made for each frame, which saves a sixth. `lib/film.dart` takes out
single bright specks before it smooths a frame, and steadies what stands still
with the frames beside it, or the walls would shimmer. The part of the plate
that a film shows is also written down in `R99Reel`
(`lib/core/widgets/r99/r99_film.dart`); change both together. If a plate
changes, render its four pairs again, by night and by day.

## The sand of a session

`bin/glass.dart` traces the glass of the `focus` scene from full to empty, 25
levels in one `.r99` file, and prints how far below the neck the hill begins at
each of them.

```
dart compile exe bin/glass.dart -o glass.exe
./glass.exe night 24 ../../assets/r99/morph/glass_night.r99
```

The part of the plate it covers is `R99Sand.glass` in
`lib/core/widgets/r99/r99_sand.dart`, and the hills are `_GrainPainter._hills`.

## What the app adds

`lib/core/widgets/r99/r99_room.dart` draws the rain in the window and the hands
of the tower clock over the picture. The program prints where the clock is, as
fractions of the picture; `project` in `lib/tracer.dart` gives the same for the
corners of the window and its bars (`RoomSpec`). If the room or the camera
changes, copy the new values to `_Anchor` in that file and render every plate
again.
