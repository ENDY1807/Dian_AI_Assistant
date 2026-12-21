import 'package:flutter_test/flutter_test.dart';
import 'package:dian_companion/core/api_client.dart';
import 'package:dian_companion/main.dart';

void main() {
  testWidgets('DIAN AI Companion renders bottom navigation shell', (WidgetTester tester) async {
    await tester.pumpWidget(
      DianCompanionApp(apiClient: DianApiClient(baseUrl: 'http://127.0.0.1:8000')),
    );
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('Memory'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
  });
}
