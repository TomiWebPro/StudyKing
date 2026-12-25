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
quality. A final plate takes two to four minutes on 16 cores; 480 pixels and 9
samples are enough to judge a change.

`lib/scenes.dart` also holds the materials. What makes them look like things
and not like plastic: wear only at the edges and where hands go, relief that
fades where a surface is seen from the side (or it glitters), stones and grain
of several sizes, and reflections of a room that is not there (`_studio` in
`lib/tracer.dart`). Judge them on a crop at full size, not on the whole plate.

## The town outside

`lib/town.dart` holds the roofs, chimneys and the clock tower, and
`bin/town.dart` traces them in five depths, each also where another one stands
before it:

```
dart compile exe bin/town.dart -o town.exe
./town.exe 16 ../../assets/r99/town.png ../../assets/r99/town_glow.png
```

`town.png` holds the depths side by side. Red is what the sky lights, blue what
the moon or the sun lights, green the warm light of windows and lamps, and alpha
says where there is anything; the sixth cell holds the clouds. `town_glow.png`
has the warm light once more, spread as damp air shows it. No hour is in them:
that is added by `lib/outside.dart` here and by
`shaders/r99_outside.frag` in the app. The two do the same sums, and so do
`R99Hour` in `lib/core/widgets/r99/r99_light.dart` and the lights in
`lib/scenes.dart`: change them together, and
`test/core/widgets/r99/r99_outside_test.dart` tells whether they still agree.

## The light that follows the phone

`bin/lamp.dart` measures the light of a night plate, with the lamp in five
places: seventeen grey cells in one picture, which its first lines explain.

```
dart compile exe bin/lamp.dart -o lamp.exe
./lamp.exe home 25 ../../assets/r99/lamp/home.jpg
```

It prints five colours. They go to `R99Relight._tints` in
`lib/core/widgets/r99/r99_relight.dart`. If a night plate changes, measure it
again; `test/core/widgets/r99/r99_relight_test.dart` checks that the lamp in
its own place leaves the plate as it is.

## The wall behind the object

`bin/behind.dart` traces the part of a plate around the object once more, for a
camera that does not see the object: the wall and the floor with its shadow on
them. The second picture is the shape of the object, the same by night and by
day.

```
dart compile exe bin/behind.dart -o behind.exe
./behind.exe home day 36 ../../assets/r99/behind/home_day.jpg ../../assets/r99/behind/home.png 80
./behind.exe home night 64 ../../assets/r99/behind/home_night.jpg shape.png 84
```

It takes half a minute on 16 cores. Only Home needs it, because only there a
camera comes through the window. If its plates change, trace these again;
`test/core/widgets/r99/r99_behind_test.dart` tells whether they still agree.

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
takes about five minutes on 16 cores.

The wall and the plinth do not move. Their grain is worked out once at the
start, on a grid of a millimetre, and looked up from then on (`lib/baked.dart`):
that made films three times as fast. Plates are rendered without it.

### On a graphics card

With `--gpu` at the end the same program lets a graphics card follow the light,
which leaves the processor free for the rest:

```
./morph.exe home subjects night 12 ../../assets/r99/morph/home_subjects_night.r99 --gpu
```

It needs OpenCL, which comes with the driver of the card, up to 3 GB of its
memory, and `lib/tracer.cl`, so run it in this folder. The driver translates
that file when it sees it for the first time, which can take a minute and a
half. `lib/opencl.dart` calls the driver, `lib/gpu.dart` paints all parts onto
maps and packs the moments of a frame, and `lib/tracer.cl` is `lib/tracer.dart`
once more, line by line: **change both together**, and compare a quick look from
each. The mean of a frame differs by less than a tenth of a step out of 255; what
is left is the noise along edges. Plates, the glass and the lamp maps use the
processor only.

A `.r99` file holds the letters `R99F`, the number of frames (16 bits), the
length of each one (32 bits) and then the JPEG files one after the other, all
little-endian. Frames are finest at both ends, 640 pixels wide, and get
down to 544 on the way in steps too small to see; the quality is lowered until
the film weighs no more than 880 KB, or 950 KB where that would make it too
coarse. `lib/jpeg.dart` writes them, with Huffman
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

`lib/core/widgets/r99/r99_room.dart` draws the rain in the window, and the
shader of the window the hands of the tower clock. The program prints where the
clock is, as fractions of the picture; `project` in `lib/tracer.dart` gives the
same for the corners of the window and its bars (`RoomSpec`). If the room or the
camera changes, copy the new values to `_Anchor` in that file, to `R99Depth` and
to the constants at the top of both shaders, and render everything again.

## The same room in 2077

The 2077 interface (`docs/core/experimental_2077_ui.md`) uses the same camera
and the same five things. `bin/scan.dart` turns their solids into short lines,
which the app draws as light, and `bin/body.dart` into faces and edges for the
things at rest. `bin/neon_room.dart` and `bin/neon_city.dart`
trace the room and the city from the shapes in `lib/neon/`. Their pictures hold
light and no colours, one lamp to a channel, so the app can set the hour by
itself.
