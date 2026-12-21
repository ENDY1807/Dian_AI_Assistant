import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dian_companion/core/api_client.dart';
import 'package:dian_companion/main.dart';

void main() {
  testWidgets('Dian AI renders sidebar drawer shell', (WidgetTester tester) async {
    await tester.pumpWidget(
      DianCompanionApp(apiClient: DianApiClient(baseUrl: 'http://127.0.0.1:8000')),
    );
    expect(find.byIcon(Icons.menu), findsOneWidget);
  });
}
