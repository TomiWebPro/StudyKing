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

`lib/core/widgets/r99/r99_room.dart` draws the rain in the window and the hands
of the tower clock over the picture. The program prints where the clock is, as
fractions of the picture; `project` in `lib/tracer.dart` gives the same for the
corners of the window and its bars (`RoomSpec`). If the room or the camera
changes, copy the new values to `_Anchor` in that file and render every plate
again.
