import 'package:flame/game.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mario_game_server/game/mario_game.dart';

void main() {
  testWidgets('MarioGame renders without error', (WidgetTester tester) async {
    await tester.pumpWidget(GameWidget(game: MarioGame()));
    expect(
      find.byWidgetPredicate((widget) => widget is GameWidget),
      findsOneWidget,
    );
  });
}
