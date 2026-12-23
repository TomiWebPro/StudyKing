import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';

void main() {
  const GeoPlace shanghai = (latitude: 31.23, longitude: 121.47);
  const GeoPlace madrid = (latitude: 40.4, longitude: -3.68);

  testWidgets('tells those who ask, again only when the world has changed', (
    tester,
  ) async {
    final hidden = ValueNotifier(false);
    addTearDown(hidden.dispose);
    final heard = <GeoPlace?>[];
    final reader = Builder(
      builder: (context) {
        heard.add(R99Surroundings.maybeOf(context)?.place);
        return const SizedBox();
      },
    );
    Widget at(GeoPlace? place) =>
        R99Surroundings(place: place, hidden: hidden, child: reader);

    await tester.pumpWidget(at(shanghai));
    await tester.pumpWidget(at(shanghai));
    expect(heard, [shanghai]);

    await tester.pumpWidget(at(madrid));
    await tester.pumpWidget(at(null));
    expect(heard, [shanghai, madrid, null]);
  });

  testWidgets('outside of the interface there is nothing to know', (
    tester,
  ) async {
    late R99Surroundings? found;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          found = R99Surroundings.maybeOf(context);
          return const SizedBox();
        },
      ),
    );
    expect(found, isNull);
  });
}
